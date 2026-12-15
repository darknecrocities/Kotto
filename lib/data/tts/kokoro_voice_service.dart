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
  bool get fastVoiceMode;
  String get activeVoiceLabel;

  void setFastVoiceMode(bool enabled);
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
  final Map<String, (Uint8List, int)> _wavCache = {};
  final Map<String, Map<String, String>?> _cachedNativeVoices = {};
  bool _kokoroReady = false;
  bool _extracting = false;
  bool _nativeInitialized = false;
  bool _fastVoiceMode = true; // Default to <0.3s Instant Male; 1-tap switch to Kokoro Studio

  int _activeDurationMs = 0;
  double _chunkProgressStart = 0.0;
  double _chunkProgressSpan = 1.0;
  Completer<void>? _chunkCompleteCompleter;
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
  bool get fastVoiceMode => _fastVoiceMode;

  @override
  void setFastVoiceMode(bool enabled) {
    _fastVoiceMode = enabled;
  }

  @override
  String get activeVoiceLabel => _fastVoiceMode
      ? 'Instant Male Japanese (~0.3s)'
      : (_kokoroReady
          ? 'Kokoro Studio Male (Kumo)'
          : (_extracting ? 'Warming Kumo Studio...' : 'Instant Male Japanese'));

  @override
  Future<void> initialize({VoidCallback? onStatusChanged}) async {
    await _configureAudioPlayer();
    await _initNativeFallback();

    if (_kokoroReady || _extracting) return;
    _extracting = true;
    onStatusChanged?.call();

    try {
      final supportDir = await getApplicationSupportDirectory();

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
        final local = (pos.inMilliseconds / _activeDurationMs).clamp(0.0, 1.0);
        final global =
            (_chunkProgressStart + local * _chunkProgressSpan).clamp(0.0, 1.0);
        _activeOnProgress?.call(global);
      }
    });

    _completeSub = _player.onPlayerComplete.listen((_) {
      final pending = _chunkCompleteCompleter;
      if (pending != null && !pending.isCompleted) {
        pending.complete();
      } else {
        _completeActivePlayback();
      }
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

    if (!_fastVoiceMode && _kokoroReady && _worker.isReady) {
      final chunks = splitKanaForStreaming(cleanKana);
      if (chunks.isNotEmpty) {
        final played = await _speakStreamedKokoro(
          token: token,
          chunks: chunks,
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

  Future<(Uint8List, int)?> _synthesizeKokoroChunk({
    required String chunk,
    required int sid,
    required double speed,
  }) async {
    final codepoints = JapaneseKokoroPhonemizer.toCodepoints(chunk);
    if (codepoints.isEmpty) return null;

    final cacheKey = '${codepoints.join(",")}|$speed';
    final cached = _wavCache[cacheKey];
    if (cached != null) return cached;

    final sw = Stopwatch()..start();
    final res = await _worker.synthesize(
      phonemeCodepoints: codepoints,
      sid: sid,
      speed: speed,
    );
    sw.stop();

    final bytes = res.wavBytes;
    if (!res.ok || res.durationMs <= 0 || bytes == null || bytes.length < 64) {
      debugPrint('Kokoro chunk synth failed (${res.error})');
      return null;
    }

    if (_wavCache.length >= 32) {
      _wavCache.remove(_wavCache.keys.first);
    }
    final entry = (bytes, res.durationMs);
    _wavCache[cacheKey] = entry;
    debugPrint(
      'Kotto Kokoro chunk (${chunk.length}ch): ${res.durationMs}ms audio in ${sw.elapsedMilliseconds}ms',
    );
    return entry;
  }

  Future<bool> _speakStreamedKokoro({
    required int token,
    required List<String> chunks,
    required int sid,
    required double speed,
  }) async {
    final totalChars =
        chunks.fold<int>(0, (sum, c) => sum + c.length).clamp(1, 100000);

    Future<(Uint8List, int)?>? nextFuture = _synthesizeKokoroChunk(
      chunk: chunks.first,
      sid: sid,
      speed: speed,
    );

    var playedAny = false;
    var charsSoFar = 0;

    for (var i = 0; i < chunks.length; i++) {
      final chunkAudio = await nextFuture;
      if (token != _playbackToken) return playedAny;
      if (chunkAudio == null) {
        if (!playedAny) return false;
        break;
      }

      // Immediately prefetch next chunk in background while current chunk plays.
      nextFuture = (i + 1 < chunks.length)
          ? _synthesizeKokoroChunk(
              chunk: chunks[i + 1],
              sid: sid,
              speed: speed,
            )
          : null;

      final wavBytes = chunkAudio.$1;
      final durationMs = chunkAudio.$2;
      _chunkProgressStart = charsSoFar / totalChars;
      _chunkProgressSpan = chunks[i].length / totalChars;
      charsSoFar += chunks[i].length;

      final doneCompleter = Completer<void>();
      _chunkCompleteCompleter = doneCompleter;
      _activeDurationMs = durationMs;
      _startSmoothProgressTicker(token, durationMs);

      try {
        await _player.play(BytesSource(wavBytes, mimeType: 'audio/wav'));
        playedAny = true;
      } catch (e) {
        debugPrint('AudioPlayer chunk play failed: $e');
        _stopProgressTicker();
        _chunkCompleteCompleter = null;
        return playedAny;
      }

      await doneCompleter.future.timeout(
        Duration(milliseconds: durationMs + 1500),
        onTimeout: () {},
      );
      _stopProgressTicker();
      _chunkCompleteCompleter = null;
      if (token != _playbackToken) return true;
    }

    if (token == _playbackToken) {
      _completeActivePlayback();
    }
    return playedAny;
  }

  void _startSmoothProgressTicker(int token, int durationMs) {
    _stopProgressTicker();
    final safeDuration = durationMs < 200 ? 200 : durationMs;
    _playbackWatch = Stopwatch()..start();
    _activeOnProgress?.call(_chunkProgressStart.clamp(0.01, 0.99));

    _progressTimer = Timer.periodic(const Duration(milliseconds: 32), (_) {
      if (token != _playbackToken) {
        _stopProgressTicker();
        return;
      }
      final elapsed = _playbackWatch?.elapsedMilliseconds ?? 0;
      final local = (elapsed / safeDuration).clamp(0.0, 1.0);
      final global =
          (_chunkProgressStart + local * _chunkProgressSpan).clamp(0.0, 1.0);
      _activeOnProgress?.call(global);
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
      _chunkProgressStart = 0.0;
      _chunkProgressSpan = 1.0;
      _activeDurationMs = estimatedMs;
      _startSmoothProgressTicker(token, estimatedMs);
      await _nativeTts.speak(text);
    } catch (_) {
      _completeActivePlayback();
    }
  }

  Future<void> _selectPreferredNativeMaleVoice(String languageCode) async {
    if (_cachedNativeVoices.containsKey(languageCode)) {
      final cached = _cachedNativeVoices[languageCode];
      if (cached != null) {
        try { await _nativeTts.setVoice(cached); } catch (_) {}
      }
      return;
    }
    try {
      final dynamic rawVoices = await _nativeTts.getVoices;
      if (rawVoices is! List) {
        _cachedNativeVoices[languageCode] = null;
        return;
      }
      final preferred = languageCode == 'ja-JP'
          ? ['otoya', 'hattori', 'ja-jp-x-jad-local', 'ja-jp-x-jac-local', 'keita']
          : ['daniel', 'aaron', 'alex', 'en-us-x-iom-local'];
      final prefix = languageCode.substring(0, 2).toLowerCase();
      for (final target in preferred) {
        for (final voice in rawVoices) {
          if (voice is Map) {
            final name = (voice['name'] ?? '').toString().toLowerCase();
            final locale = (voice['locale'] ?? '').toString().toLowerCase();
            if (name.contains(target) && locale.startsWith(prefix)) {
              final map = {'name': voice['name'].toString(), 'locale': voice['locale'].toString()};
              _cachedNativeVoices[languageCode] = map;
              await _nativeTts.setVoice(map);
              return;
            }
          }
        }
      }
      _cachedNativeVoices[languageCode] = null;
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
    final pending = _chunkCompleteCompleter;
    _chunkCompleteCompleter = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete();
    }
    _activeOnProgress = null;
    _activeOnComplete = null;
    _activeDurationMs = 0;
    _chunkProgressStart = 0.0;
    _chunkProgressSpan = 1.0;
    try { await _player.release(); } catch (_) {}
    try { await _nativeTts.stop(); } catch (_) {}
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
