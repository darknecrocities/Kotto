import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

import '../../domain/models/translation_models.dart';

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

class _WhisperDecodeRequest {
  const _WhisperDecodeRequest({
    required this.encoderPath,
    required this.decoderPath,
    required this.tokensPath,
    required this.language,
    required this.pcm16Bytes,
  });

  final String encoderPath;
  final String decoderPath;
  final String tokensPath;
  final String language;
  final Uint8List pcm16Bytes;
}

/// Trims dead leading/trailing silence (keeping 200ms margin) and normalizes
/// quiet speech amplitude to ~0.85 peak (max 6x gain) so Whisper-base produces
/// cleaner Japanese and English transcripts with fewer repetition hallucinations.
Float32List trimAndNormalizePcm16(Uint8List pcm16Bytes) {
  final sampleCount = pcm16Bytes.length ~/ 2;
  if (sampleCount < 1600) return Float32List(0);

  final byteData = ByteData.sublistView(pcm16Bytes);
  final raw = Float32List(sampleCount);
  for (var i = 0; i < sampleCount; i++) {
    raw[i] = byteData.getInt16(i * 2, Endian.little) / 32768.0;
  }

  // Locate first and last 20ms frame (320 samples @ 16kHz) above noise floor
  const frameLen = 320;
  const threshold = 0.015;
  var firstVoice = -1;
  var lastVoice = -1;
  for (var offset = 0; offset + frameLen <= sampleCount; offset += frameLen) {
    var sumSq = 0.0;
    for (var j = 0; j < frameLen; j++) {
      final s = raw[offset + j];
      sumSq += s * s;
    }
    if (math.sqrt(sumSq / frameLen) >= threshold) {
      firstVoice = firstVoice == -1 ? offset : firstVoice;
      lastVoice = offset + frameLen;
    }
  }

  const pad = 3200; // 200ms @ 16kHz
  final start = firstVoice == -1 ? 0 : math.max(0, firstVoice - pad);
  final end = lastVoice == -1 ? sampleCount : math.min(sampleCount, lastVoice + pad);
  final trimmed = Float32List.sublistView(raw, start, end);

  var peak = 0.0;
  for (var i = 0; i < trimmed.length; i++) {
    final a = trimmed[i].abs();
    if (a > peak) peak = a;
  }
  if (peak <= 0.005) return trimmed;

  final gain = math.min(6.0, 0.85 / peak);
  if (gain <= 1.05) return trimmed;

  final out = Float32List(trimmed.length);
  for (var i = 0; i < trimmed.length; i++) {
    out[i] = (trimmed[i] * gain).clamp(-1.0, 1.0);
  }
  return out;
}

/// Top-level Isolate worker: decodes 16kHz PCM16 audio via Whisper-base INT8
/// (100% offline, supports both English and Japanese without OS SpeechRecognizer).
String _decodeWhisperInIsolate(_WhisperDecodeRequest req) {
  final samples = trimAndNormalizePcm16(req.pcm16Bytes);
  if (samples.length < 1600) return '';

  sherpa_onnx.initBindings();
  final config = sherpa_onnx.OfflineRecognizerConfig(
    model: sherpa_onnx.OfflineModelConfig(
      whisper: sherpa_onnx.OfflineWhisperModelConfig(
        encoder: req.encoderPath,
        decoder: req.decoderPath,
        language: req.language,
        task: 'transcribe',
      ),
      tokens: req.tokensPath,
      modelType: 'whisper',
      numThreads: 4,
      provider: 'cpu',
      debug: false,
    ),
  );

  final recognizer = sherpa_onnx.OfflineRecognizer(config);
  final stream = recognizer.createStream();
  try {
    stream.acceptWaveform(samples: samples, sampleRate: 16000);
    recognizer.decode(stream);
    return recognizer.getResult(stream).text.trim();
  } finally {
    stream.free();
    recognizer.free();
  }
}

/// 100% offline on-device speech recognizer powered by direct 16kHz PCM mic
/// capture (`record`) + bundled `sherpa_onnx` Whisper-tiny INT8 (EN + JA).
/// Eliminates Samsung/Google OS SpeechRecognizer errors completely.
class OnDeviceSpeechService implements KottoSpeechEngine {
  static const String _sentinelName = '.whisper_base_v1_ready';
  static const String _encoderFile = 'base-encoder.int8.onnx';
  static const String _decoderFile = 'base-decoder.int8.onnx';
  static const String _tokensFile = 'base-tokens.txt';
  static const int _maxCaptureBytes = 16000 * 2 * 28; // 28 seconds max
  static const double _speechRmsThreshold = 0.022;
  static const int _postSpeechSilenceMs = 1550;

  final AudioRecorder _recorder = AudioRecorder();
  String? _modelDir;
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
  bool get isAvailable => _ready;

  @override
  Future<bool> initialize() async {
    if (_ready) return true;
    if (_preparing) return false;
    _preparing = true;

    try {
      final supportDir = await getApplicationSupportDirectory();
      final dir = Directory(p.join(supportDir.path, 'whisper_base_v1'));
      await dir.create(recursive: true);

      final sentinel = File(p.join(dir.path, _sentinelName));
      if (!await sentinel.exists()) {
        await _extractBundledWhisperAssets(dir.path);
        await sentinel.writeAsString('ok');
      }

      final enc = File(p.join(dir.path, _encoderFile));
      final dec = File(p.join(dir.path, _decoderFile));
      final tok = File(p.join(dir.path, _tokensFile));
      if (await enc.exists() && await dec.exists() && await tok.exists()) {
        _modelDir = dir.path;
        _ready = true;
        debugPrint('Kotto Whisper-base INT8 offline ASR ready (EN + JA).');
      }
      return _ready;
    } catch (e) {
      debugPrint('Kotto Whisper ASR init failed: $e');
      _ready = false;
      return false;
    } finally {
      _preparing = false;
    }
  }

  Future<void> _extractBundledWhisperAssets(String targetDir) async {
    const files = [_encoderFile, _decoderFile, _tokensFile];
    for (final name in files) {
      final data = await rootBundle.load('assets/models/whisper/$name');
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
    if (!modelOk || _modelDir == null) {
      onError('Offline Whisper voice model is not ready yet. Please try again.');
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

    if (direction == null || _modelDir == null || bytes.length < 3200) {
      onDone?.call();
      return;
    }

    onResult?.call('Transcribing locally...', false);
    final lang = direction == TranslationDirection.enToJa ? 'en' : 'ja';
    final dirPath = _modelDir!;

    try {
      final sw = Stopwatch()..start();
      final rawText = await Isolate.run(
        () => _decodeWhisperInIsolate(
          _WhisperDecodeRequest(
            encoderPath: p.join(dirPath, _encoderFile),
            decoderPath: p.join(dirPath, _decoderFile),
            tokensPath: p.join(dirPath, _tokensFile),
            language: lang,
            pcm16Bytes: bytes,
          ),
        ),
      );
      sw.stop();

      final cleaned = _sanitizeWhisperOutput(rawText);
      debugPrint(
        'Kotto Whisper ASR ($lang, ${(bytes.length / 32000).toStringAsFixed(1)}s audio -> ${sw.elapsedMilliseconds}ms): "$cleaned"',
      );

      if (cleaned.isEmpty) {
        onError?.call('No speech detected. Speak clearly and try again.');
      } else {
        onResult?.call(cleaned, true);
      }
    } catch (e) {
      debugPrint('Kotto Whisper decode error: $e');
      onError?.call('Offline transcription failed. Please try again.');
    }
  }

  String _sanitizeWhisperOutput(String raw) {
    final stripped = raw
        .replaceAll(RegExp(r'\[[^\]]*\]'), '')
        .replaceAll(RegExp(r'\([^)]*\)'), '')
        .replaceAllMapped(
          RegExp(r'([\u3040-\u30FF\u4E00-\u9FFF]{2,8}[、,\s]*)\1+'),
          (m) => m.group(1)!,
        )
        .trim();
    if (stripped.isEmpty || RegExp(r'^[.。,、?!？！\s]+$').hasMatch(stripped)) {
      return '';
    }
    return stripped;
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
}
