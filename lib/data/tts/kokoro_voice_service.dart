import 'dart:io';
import 'dart:isolate';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

import '../../domain/services/japanese_kokoro_phonemizer.dart';

abstract class KottoVoiceEngine {
  bool get isKokoroReady;
  bool get isExtracting;
  String get activeVoiceLabel;

  Future<void> initialize({VoidCallback? onStatusChanged});
  Future<void> speakJapanese({
    required String ttsKanaText,
    required String displayText,
    required double speed,
    required VoidCallback onComplete,
  });
  Future<void> speakEnglish({
    required String text,
    required double speed,
    required VoidCallback onComplete,
  });
  Future<void> stop();
  Future<void> dispose();
}

class _KokoroSynthesisRequest {
  const _KokoroSynthesisRequest({
    required this.modelPath,
    required this.voicesPath,
    required this.tokensPath,
    required this.phonemeCodepoints,
    required this.sid,
    required this.speed,
    required this.outputWavPath,
  });

  final String modelPath;
  final String voicesPath;
  final String tokensPath;
  final List<int> phonemeCodepoints;
  final int sid;
  final double speed;
  final String outputWavPath;
}

/// Top-level Isolate worker so ONNX neural TTS synthesis never drops UI frames.
bool _synthesizeKokoroWav(_KokoroSynthesisRequest req) {
  sherpa_onnx.initBindings();
  final config = sherpa_onnx.OfflineTtsConfig(
    model: sherpa_onnx.OfflineTtsModelConfig(
      kokoro: sherpa_onnx.OfflineTtsKokoroModelConfig(
        model: req.modelPath,
        voices: req.voicesPath,
        tokens: req.tokensPath,
      ),
      numThreads: 1,
      provider: 'cpu',
      debug: false,
    ),
  );

  final tts = sherpa_onnx.OfflineTts(config);
  try {
    final audio = tts.generateWithConfig(
      text: '',
      config: sherpa_onnx.OfflineTtsGenerationConfig(
        sid: req.sid,
        speed: req.speed,
        phonemeCodepoints: [req.phonemeCodepoints],
      ),
    );
    if (audio.samples.isEmpty) return false;
    return sherpa_onnx.writeWave(
      filename: req.outputWavPath,
      samples: audio.samples,
      sampleRate: audio.sampleRate,
    );
  } finally {
    tts.free();
  }
}

/// Bundled offline neural TTS engine powered by Sherpa-ONNX Kokoro INT8
/// (`jm_kumo`, speaker ID 41 — natural Japanese male voice) driven by
/// deterministic Japanese IPA codepoints, with fallback to native OS male voices.
class KokoroVoiceService implements KottoVoiceEngine {
  static const int _japaneseMaleSid = 41; // jm_kumo (Kokoro v1.0)
  static const String _sentinelName = '.kokoro_v2_ready';

  final AudioPlayer _player = AudioPlayer();
  final FlutterTts _nativeTts = FlutterTts();

  bool _kokoroReady = false;
  bool _extracting = false;
  bool _nativeInitialized = false;
  String? _modelDir;
  String? _wavPath;
  VoidCallback? _pendingComplete;

  @override
  bool get isKokoroReady => _kokoroReady;

  @override
  bool get isExtracting => _extracting;

  @override
  String get activeVoiceLabel => _kokoroReady
      ? 'Kokoro Neural Male (Kumo)'
      : (_extracting ? 'Preparing Kumo Neural Male...' : 'Device Male Fallback');

  @override
  Future<void> initialize({VoidCallback? onStatusChanged}) async {
    await _initNativeFallback();
    _player.onPlayerComplete.listen((_) {
      final cb = _pendingComplete;
      _pendingComplete = null;
      cb?.call();
    });

    if (_kokoroReady || _extracting) return;
    _extracting = true;
    onStatusChanged?.call();

    try {
      final supportDir = await getApplicationSupportDirectory();
      final cacheDir = await getTemporaryDirectory();
      final dir = Directory(p.join(supportDir.path, 'kokoro_v1_0'));
      await dir.create(recursive: true);

      // Single-slot reusable WAV path (idempotent, zero disk accumulation).
      _wavPath = p.join(cacheDir.path, 'kotto_active_speech.wav');

      final sentinel = File(p.join(dir.path, _sentinelName));
      if (!await sentinel.exists()) {
        await _extractBundledKokoroAssets(dir.path);
        await sentinel.writeAsString('ok');
      }

      final modelFile = File(p.join(dir.path, 'model.int8.onnx'));
      final voicesFile = File(p.join(dir.path, 'voices.bin'));
      final tokensFile = File(p.join(dir.path, 'tokens.txt'));

      if (await modelFile.exists() &&
          await voicesFile.exists() &&
          await tokensFile.exists()) {
        _modelDir = dir.path;
        _kokoroReady = true;
      }
    } catch (e) {
      debugPrint('Kokoro asset preparation skipped (using native fallback): $e');
      _kokoroReady = false;
    } finally {
      _extracting = false;
      onStatusChanged?.call();
    }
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
      _nativeTts.setCompletionHandler(() {
        final cb = _pendingComplete;
        _pendingComplete = null;
        cb?.call();
      });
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
    required VoidCallback onComplete,
  }) async {
    await stop();
    _pendingComplete = onComplete;

    final cleanKana = ttsKanaText.trim().isNotEmpty ? ttsKanaText.trim() : displayText.trim();
    if (cleanKana.isEmpty) {
      _finishImmediately();
      return;
    }

    if (_kokoroReady && _modelDir != null && _wavPath != null) {
      final codepoints = JapaneseKokoroPhonemizer.toCodepoints(cleanKana);
      if (codepoints.isNotEmpty) {
        final played = await _trySpeakWithKokoro(
          phonemeCodepoints: codepoints,
          sid: _japaneseMaleSid,
          speed: speed,
        );
        if (played) return;
      }
    }

    await _speakNativeMale(
      text: displayText.trim().isNotEmpty ? displayText.trim() : cleanKana,
      languageCode: 'ja-JP',
      speed: speed,
    );
  }

  @override
  Future<void> speakEnglish({
    required String text,
    required double speed,
    required VoidCallback onComplete,
  }) async {
    await stop();
    _pendingComplete = onComplete;
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      _finishImmediately();
      return;
    }

    await _speakNativeMale(
      text: trimmed,
      languageCode: 'en-US',
      speed: speed,
    );
  }

  Future<bool> _trySpeakWithKokoro({
    required List<int> phonemeCodepoints,
    required int sid,
    required double speed,
  }) async {
    final modelDir = _modelDir!;
    final wavPath = _wavPath!;
    try {
      final ok = await Isolate.run(
        () => _synthesizeKokoroWav(
          _KokoroSynthesisRequest(
            modelPath: p.join(modelDir, 'model.int8.onnx'),
            voicesPath: p.join(modelDir, 'voices.bin'),
            tokensPath: p.join(modelDir, 'tokens.txt'),
            phonemeCodepoints: phonemeCodepoints,
            sid: sid,
            speed: speed,
            outputWavPath: wavPath,
          ),
        ),
      );
      if (!ok) return false;
      final file = File(wavPath);
      if (!await file.exists() || await file.length() < 64) return false;
      debugPrint(
        'Kotto Kokoro TTS (ja sid=$sid speed=$speed): ${await file.length()} bytes',
      );
      await _player.play(DeviceFileSource(wavPath));
      return true;
    } catch (e) {
      debugPrint('Kokoro synthesis error (falling back to native male TTS): $e');
      return false;
    }
  }

  Future<void> _speakNativeMale({
    required String text,
    required String languageCode,
    required double speed,
  }) async {
    try {
      await _nativeTts.setLanguage(languageCode);
      await _selectPreferredNativeMaleVoice(languageCode);
      // FlutterTts speechRate is normalized around 0.50 on mobile platforms.
      final mappedRate = (0.48 * speed).clamp(0.28, 0.65);
      await _nativeTts.setSpeechRate(mappedRate);
      await _nativeTts.setPitch(languageCode == 'ja-JP' ? 0.92 : 0.96);
      await _nativeTts.speak(text);
    } catch (_) {
      _finishImmediately();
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
    } catch (_) {
      // Retain default platform voice if enumeration is unavailable.
    }
  }

  void _finishImmediately() {
    final cb = _pendingComplete;
    _pendingComplete = null;
    cb?.call();
  }

  @override
  Future<void> stop() async {
    _pendingComplete = null;
    try {
      await _player.stop();
    } catch (_) {}
    try {
      await _nativeTts.stop();
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _player.dispose();
  }
}
