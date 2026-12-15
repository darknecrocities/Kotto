import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/services/japanese_kokoro_phonemizer.dart';
import 'kokoro_isolate_worker.dart';

abstract class KottoVoiceEngine {
  bool get isKokoroReady;
  bool get isExtracting;
  String get activeVoiceLabel;

  Future<void> initialize({VoidCallback? onStatusChanged});
  Future<void> speakJapanese({
    required String ttsKanaText,
    required String displayText,
    required double speed,
    required ValueChanged<double> onProgress,
    required VoidCallback onComplete,
  });
  Future<void> speakEnglish({
    required String text,
    required double speed,
    required ValueChanged<double> onProgress,
    required VoidCallback onComplete,
  });
  Future<void> stop();
  Future<void> dispose();
}

/// Persistent offline neural TTS engine powered by Sherpa-ONNX Kokoro INT8
/// (`jm_kumo`, speaker ID 41 — natural Japanese male voice) with live playback
/// progress tracking and reliable Stop/Replay on Android 16 & iOS.
class KokoroVoiceService implements KottoVoiceEngine {
  static const int _japaneseMaleSid = 41; // jm_kumo (Kokoro v1.0)
  static const String _sentinelName = '.kokoro_v2_ready';

  final AudioPlayer _player = AudioPlayer();
  final FlutterTts _nativeTts = FlutterTts();
  final KokoroIsolateWorker _worker = KokoroIsolateWorker();

  int _playbackToken = 0;
  int _slotIndex = 0;
  final Map<String, (Uint8List, int)> _wavCache = {};
  bool _kokoroReady = false;
  bool _extracting = false;
  bool _nativeInitialized = false;
  String? _cacheDir;

  int _activeDurationMs = 0;
  ValueChanged<double>? _activeOnProgress;
  VoidCallback? _activeOnComplete;
  Timer? _progressTimer;
  Stopwatch? _playbackWatch;
  StreamSubscription<void>? _completeSub;
  StreamSubscription<Duration>? _positionSub;

  @override
  bool get isKokoroReady => _kokoroReady;

  @override
  bool get isExtracting => _extracting;

  @override
  String get activeVoiceLabel => _kokoroReady
      ? 'Kokoro Neural Male (Kumo)'
      : (_extracting ? 'Warming Kumo Neural Male...' : 'Device Male Fallback');

  @override
  Future<void> initialize({VoidCallback? onStatusChanged}) async {
    await _configureAudioPlayer();
    await _initNativeFallback();

    if (_kokoroReady || _extracting) return;
    _extracting = true;
    onStatusChanged?.call();

    try {
      final supportDir = await getApplicationSupportDirectory();
      final cacheDir = await getTemporaryDirectory();
      _cacheDir = cacheDir.path;

      final dir = Directory(p.join(supportDir.path, 'kokoro_v1_0'));
      await dir.create(recursive: true);

      final sentinel = File(p.join(dir.path, _sentinelName));
      if (!await sentinel.exists()) {
        await _extractBundledKokoroAssets(dir.path);
        await sentinel.writeAsString('ok');
      }

      final modelPath = p.join(dir.path, 'model.int8.onnx');
      final voicesPath = p.join(dir.path, 'voices.bin');
      final tokensPath = p.join(dir.path, 'tokens.txt');

      if (await File(modelPath).exists() &&
          await File(voicesPath).exists() &&
          await File(tokensPath).exists()) {
        _kokoroReady = await _worker.start(
          modelPath: modelPath,
          voicesPath: voicesPath,
          tokensPath: tokensPath,
        );
        if (_kokoroReady) {
          debugPrint('Kotto Kokoro persistent worker warm and ready (jm_kumo sid=41).');
        }
      }
    } catch (e) {
      debugPrint('Kokoro init skipped (native fallback active): $e');
      _kokoroReady = false;
    } finally {
      _extracting = false;
      onStatusChanged?.call();
    }
  }

  Future<void> _configureAudioPlayer() async {
    if (_completeSub != null) return;
    try {
      await _player.setReleaseMode(ReleaseMode.release);
      await _player.setVolume(1.0);
      await _player.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            isSpeakerphoneOn: false,
            stayAwake: false,
            contentType: AndroidContentType.speech,
            usageType: AndroidUsageType.media,
            audioFocus: AndroidAudioFocus.gainTransientMayDuck,
          ),
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.playback,
            options: const {AVAudioSessionOptions.duckOthers},
          ),
        ),
      );
    } catch (_) {}

    _positionSub = _player.onPositionChanged.listen((pos) {
      if (_activeDurationMs > 0 && _activeOnProgress != null) {
        final fraction = (pos.inMilliseconds / _activeDurationMs).clamp(0.0, 1.0);
        _activeOnProgress?.call(fraction);
      }
    });

    _completeSub = _player.onPlayerComplete.listen((_) {
      _completeActivePlayback();
    });
  }

  Future<void> _extractBundledKokoroAssets(String targetDir) async {
    const directFiles = ['model.int8.onnx', 'voices.bin', 'tokens.txt'];
    for (final name in directFiles) {
      final data = await rootBundle.load('assets/models/kokoro/$name');
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      await File(p.join(targetDir, name)).writeAsBytes(bytes, flush: true);
    }
  }

  Future<void> _initNativeFallback() async {
    if (_nativeInitialized) return;
    try {
      await _nativeTts.setVolume(1.0);
      await _nativeTts.setPitch(0.95);
      _nativeTts.setCompletionHandler(_completeActivePlayback);
      _nativeInitialized = true;
    } catch (_) {
      _nativeInitialized = false;
    }
  }

  @override
  Future<void> speakJapanese({
    required String ttsKanaText,
    required String displayText,
    required double speed,
    required ValueChanged<double> onProgress,
    required VoidCallback onComplete,
  }) async {
    await stop();
    final token = ++_playbackToken;
    _activeOnProgress = onProgress;
    _activeOnComplete = onComplete;

    final cleanKana =
        ttsKanaText.trim().isNotEmpty ? ttsKanaText.trim() : displayText.trim();
    if (cleanKana.isEmpty) {
      _completeActivePlayback();
      return;
    }

    if (_kokoroReady && _worker.isReady && _cacheDir != null) {
      final codepoints = JapaneseKokoroPhonemizer.toCodepoints(cleanKana);
      if (codepoints.isNotEmpty) {
        final played = await _trySpeakWithPersistentKokoro(
          token: token,
          phonemeCodepoints: codepoints,
          sid: _japaneseMaleSid,
          speed: speed,
        );
        if (played || token != _playbackToken) return;
      }
    }

    if (token != _playbackToken) return;
    await _speakNativeMale(
      token: token,
      text: displayText.trim().isNotEmpty ? displayText.trim() : cleanKana,
      languageCode: 'ja-JP',
      speed: speed,
    );
  }

  @override
  Future<void> speakEnglish({
    required String text,
    required double speed,
    required ValueChanged<double> onProgress,
    required VoidCallback onComplete,
  }) async {
    await stop();
    final token = ++_playbackToken;
    _activeOnProgress = onProgress;
    _activeOnComplete = onComplete;

    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      _completeActivePlayback();
      return;
    }

    await _speakNativeMale(
      token: token,
      text: trimmed,
      languageCode: 'en-US',
      speed: speed,
    );
  }

  Future<bool> _trySpeakWithPersistentKokoro({
    required int token,
    required List<int> phonemeCodepoints,
    required int sid,
    required double speed,
  }) async {
    final cacheKey = '${phonemeCodepoints.join(",")}|$speed';
    Uint8List? wavBytes;
    int durationMs = 0;

    final cached = _wavCache[cacheKey];
    if (cached != null) {
      wavBytes = cached.$1;
      durationMs = cached.$2;
      debugPrint('Kotto Kokoro TTS cache hit ($durationMs ms audio, 0ms synth)');
    } else {
      final slot = _slotIndex;
      _slotIndex = (_slotIndex + 1) % 2;
      final wavPath = p.join(_cacheDir!, 'kotto_speech_$slot.wav');

      final sw = Stopwatch()..start();
      final res = await _worker.synthesize(
        phonemeCodepoints: phonemeCodepoints,
        sid: sid,
        speed: speed,
        outputWavPath: wavPath,
      );
      sw.stop();

      if (token != _playbackToken) return false;
      if (!res.ok || res.durationMs <= 0) {
        debugPrint('Kokoro synth failed (${res.error}), falling back to native.');
        return false;
      }

      final file = File(wavPath);
      if (!await file.exists()) return false;
      final bytes = await file.readAsBytes();
      if (bytes.length < 64) return false;

      wavBytes = bytes;
      durationMs = res.durationMs;
      if (_wavCache.length >= 16) {
        _wavCache.remove(_wavCache.keys.first);
      }
      _wavCache[cacheKey] = (bytes, durationMs);

      debugPrint(
        'Kotto Kokoro TTS (ja sid=$sid speed=$speed): ${bytes.length} bytes, ${durationMs}ms audio in ${sw.elapsedMilliseconds}ms',
      );
    }

    if (token != _playbackToken) return false;
    _activeDurationMs = durationMs;
    _startSmoothProgressTicker(token, durationMs);

    try {
      await _player.release();
      await _player.setVolume(1.0);
      await _player.play(BytesSource(wavBytes, mimeType: 'audio/wav'));
      return true;
    } catch (e) {
      debugPrint('AudioPlayer play failed: $e');
      _stopProgressTicker();
      return false;
    }
  }

  void _startSmoothProgressTicker(int token, int durationMs) {
    _stopProgressTicker();
    final safeDuration = durationMs < 250 ? 250 : durationMs;
    _playbackWatch = Stopwatch()..start();
    _activeOnProgress?.call(0.01);

    _progressTimer = Timer.periodic(const Duration(milliseconds: 32), (_) {
      if (token != _playbackToken) {
        _stopProgressTicker();
        return;
      }
      final elapsed = _playbackWatch?.elapsedMilliseconds ?? 0;
      final fraction = (elapsed / safeDuration).clamp(0.0, 1.0);
      _activeOnProgress?.call(fraction);
    });
  }

  void _stopProgressTicker() {
    _progressTimer?.cancel();
    _progressTimer = null;
    _playbackWatch?.stop();
    _playbackWatch = null;
  }

  Future<void> _speakNativeMale({
    required int token,
    required String text,
    required String languageCode,
    required double speed,
  }) async {
    try {
      await _nativeTts.setLanguage(languageCode);
      await _selectPreferredNativeMaleVoice(languageCode);
      final mappedRate = (0.48 * speed).clamp(0.28, 0.65);
      await _nativeTts.setSpeechRate(mappedRate);
      await _nativeTts.setPitch(languageCode == 'ja-JP' ? 0.92 : 0.96);

      final estimatedMs = ((text.length * 145) / speed).round().clamp(500, 12000);
      _activeDurationMs = estimatedMs;
      _startSmoothProgressTicker(token, estimatedMs);
      await _nativeTts.speak(text);
    } catch (_) {
      _completeActivePlayback();
    }
  }

  Future<void> _selectPreferredNativeMaleVoice(String languageCode) async {
    try {
      final dynamic rawVoices = await _nativeTts.getVoices;
      if (rawVoices is! List) return;

      final preferredNames = languageCode == 'ja-JP'
          ? ['otoya', 'hattori', 'ja-jp-x-jad-local', 'ja-jp-x-jac-local', 'keita']
          : ['daniel', 'aaron', 'alex', 'en-us-x-iom-local'];

      for (final target in preferredNames) {
        for (final voice in rawVoices) {
          if (voice is Map) {
            final name = (voice['name'] ?? '').toString().toLowerCase();
            final locale = (voice['locale'] ?? '').toString().toLowerCase();
            if (name.contains(target) &&
                locale.startsWith(languageCode.substring(0, 2).toLowerCase())) {
              await _nativeTts.setVoice({
                'name': voice['name'].toString(),
                'locale': voice['locale'].toString(),
              });
              return;
            }
          }
        }
      }
    } catch (_) {}
  }

  void _completeActivePlayback() {
    _stopProgressTicker();
    _activeOnProgress?.call(1.0);
    _activeOnProgress = null;
    final cb = _activeOnComplete;
    _activeOnComplete = null;
    cb?.call();
  }

  @override
  Future<void> stop() async {
    _playbackToken++;
    _stopProgressTicker();
    _activeOnProgress = null;
    _activeOnComplete = null;
    _activeDurationMs = 0;
    try {
      await _player.release();
    } catch (_) {}
    try {
      await _nativeTts.stop();
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _completeSub?.cancel();
    await _positionSub?.cancel();
    _worker.dispose();
    await _player.dispose();
  }
}
