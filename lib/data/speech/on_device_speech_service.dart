import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../domain/models/translation_models.dart';
import 'sensevoice_isolate_worker.dart';

export 'sensevoice_isolate_worker.dart'
    show trimAndNormalizePcm16, sanitizeSenseVoiceOutput;

abstract class KottoSpeechEngine {
  bool get isAvailable;
  Future<bool> initialize();
  Future<void> startListening({
    required TranslationDirection direction,
    required void Function(String words, bool isFinal) onResult,
    required void Function(double normalizedLevel) onSoundLevel,
    required void Function(String message) onError,
    required VoidCallback onDone,
  });
  Future<void> stop();
}

/// 100% offline on-device speech recognizer powered by direct 16kHz PCM mic
/// capture (`record`) + persistent warm `sherpa_onnx` SenseVoice-Small INT8
/// (EN + JA + code-switching, ~0.3-0.6s latency, zero OS SpeechRecognizer errors).
class OnDeviceSpeechService implements KottoSpeechEngine {
  static const String _sentinelName = '.sensevoice_int8_v1_ready';
  static const String _modelFile = 'model.int8.onnx';
  static const String _tokensFile = 'tokens.txt';
  static const int _maxCaptureBytes = 16000 * 2 * 28; // 28 seconds max
  static const double _speechRmsThreshold = 0.022;
  static const int _postSpeechSilenceMs = 1550;

  final AudioRecorder _recorder = AudioRecorder();
  final SenseVoiceIsolateWorker _worker = SenseVoiceIsolateWorker();
  bool _ready = false;
  bool _preparing = false;

  StreamSubscription<Uint8List>? _pcmSub;
  BytesBuilder? _pcmBuffer;
  bool _isRecording = false;
  bool _hasSpeech = false;
  DateTime? _silenceStartedAt;
  TranslationDirection? _activeDirection;
  void Function(String words, bool isFinal)? _activeOnResult;
  void Function(String message)? _activeOnError;
  VoidCallback? _activeOnDone;

  @override
  bool get isAvailable => _ready && _worker.isReady;

  @override
  Future<bool> initialize() async {
    if (_ready && _worker.isReady) return true;
    if (_preparing) return false;
    _preparing = true;

    try {
      final supportDir = await getApplicationSupportDirectory();
      final dir = Directory(p.join(supportDir.path, 'sensevoice_int8_v1'));
      await dir.create(recursive: true);

      final sentinel = File(p.join(dir.path, _sentinelName));
      if (!await sentinel.exists()) {
        await _extractBundledSenseVoiceAssets(dir.path);
        await sentinel.writeAsString('ok');
      }

      final modelPath = p.join(dir.path, _modelFile);
      final tokensPath = p.join(dir.path, _tokensFile);
      if (await File(modelPath).exists() && await File(tokensPath).exists()) {
        _ready = await _worker.start(
          modelPath: modelPath,
          tokensPath: tokensPath,
        );
        if (_ready) {
          debugPrint('Kotto SenseVoice-Small INT8 persistent worker warm and ready (EN + JA).');
        }
      }
      return _ready;
    } catch (e) {
      debugPrint('Kotto SenseVoice ASR init failed: $e');
      _ready = false;
      return false;
    } finally {
      _preparing = false;
    }
  }

  Future<void> _extractBundledSenseVoiceAssets(String targetDir) async {
    const files = [_modelFile, _tokensFile];
    for (final name in files) {
      final data = await rootBundle.load('assets/models/sensevoice/$name');
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      await File(p.join(targetDir, name)).writeAsBytes(bytes, flush: true);
    }
  }

  @override
  Future<void> startListening({
    required TranslationDirection direction,
    required void Function(String words, bool isFinal) onResult,
    required void Function(double normalizedLevel) onSoundLevel,
    required void Function(String message) onError,
    required VoidCallback onDone,
  }) async {
    final modelOk = await initialize();
    if (!modelOk || !_worker.isReady) {
      onError('Offline SenseVoice model is warming up. Please try again.');
      return;
    }

    final hasPermission = await _recorder.hasPermission();
    if (!hasPermission) {
      onError('Microphone permission is required for live voice translation.');
      return;
    }

    await _cleanupRecordingOnly();
    _activeDirection = direction;
    _activeOnResult = onResult;
    _activeOnError = onError;
    _activeOnDone = onDone;
    _pcmBuffer = BytesBuilder(copy: false);
    _hasSpeech = false;
    _silenceStartedAt = null;
    _isRecording = true;

    // Pre-warm exact target language ('en' or 'ja') in background while user speaks.
    _worker.prewarmLanguage(
      direction == TranslationDirection.enToJa ? 'en' : 'ja',
    );

    try {
      final stream = await _recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
        ),
      );

      onResult('Listening (${direction.sourceLabel}) — tap Stop when done...', false);

      _pcmSub = stream.listen(
        (chunk) {
          if (!_isRecording) return;
          _pcmBuffer?.add(chunk);

          final rms = _computeChunkRms(chunk);
          final visualLevel = (rms * 5.5).clamp(0.08, 1.0);
          onSoundLevel(visualLevel);

          final now = DateTime.now();
          if (rms >= _speechRmsThreshold) {
            if (!_hasSpeech) {
              _hasSpeech = true;
              onResult('Hearing ${direction.sourceLabel}...', false);
            }
            _silenceStartedAt = null;
          } else if (_hasSpeech) {
            _silenceStartedAt ??= now;
            if (now.difference(_silenceStartedAt!).inMilliseconds >=
                _postSpeechSilenceMs) {
              _finishAndTranscribe();
            }
          }

          if ((_pcmBuffer?.length ?? 0) >= _maxCaptureBytes) {
            _finishAndTranscribe();
          }
        },
        onError: (Object err) {
          debugPrint('Kotto PCM stream error: $err');
          _isRecording = false;
          _activeOnError?.call('Microphone capture error. Please try again.');
        },
      );
    } catch (e) {
      debugPrint('Kotto AudioRecorder startStream failed: $e');
      _isRecording = false;
      onError('Could not open microphone. Please check audio permissions.');
    }
  }

  @override
  Future<void> stop() async {
    if (_isRecording) {
      await _finishAndTranscribe();
    } else {
      await _cleanupRecordingOnly();
    }
  }

  Future<void> _finishAndTranscribe() async {
    if (!_isRecording) return;
    _isRecording = false;

    final bytes = _pcmBuffer?.takeBytes() ?? Uint8List(0);
    final direction = _activeDirection;
    final onResult = _activeOnResult;
    final onError = _activeOnError;
    final onDone = _activeOnDone;
    await _cleanupRecordingOnly();

    if (direction == null || !_worker.isReady || bytes.length < 3200) {
      onDone?.call();
      return;
    }

    onResult?.call('Transcribing locally...', false);
    final lang = direction == TranslationDirection.enToJa ? 'en' : 'ja';

    try {
      final sw = Stopwatch()..start();
      final cleaned = await _worker.transcribe(bytes, language: lang);
      sw.stop();

      debugPrint(
        'Kotto SenseVoice ASR ($lang, ${(bytes.length / 32000).toStringAsFixed(1)}s audio -> ${sw.elapsedMilliseconds}ms): "$cleaned"',
      );

      if (cleaned.isEmpty) {
        onError?.call('No speech detected. Speak clearly and try again.');
      } else {
        onResult?.call(cleaned, true);
      }
    } catch (e) {
      debugPrint('Kotto SenseVoice decode error: $e');
      onError?.call('Offline transcription failed. Please try again.');
    }
  }

  double _computeChunkRms(Uint8List bytes) {
    final count = bytes.length ~/ 2;
    if (count == 0) return 0.0;
    final view = ByteData.sublistView(bytes);
    var sumSq = 0.0;
    for (var i = 0; i < count; i++) {
      final s = view.getInt16(i * 2, Endian.little) / 32768.0;
      sumSq += s * s;
    }
    return math.sqrt(sumSq / count);
  }

  Future<void> _cleanupRecordingOnly() async {
    await _pcmSub?.cancel();
    _pcmSub = null;
    try {
      if (await _recorder.isRecording()) {
        await _recorder.stop();
      }
    } catch (_) {}
  }

  void dispose() {
    _cleanupRecordingOnly();
    _worker.dispose();
  }
}
