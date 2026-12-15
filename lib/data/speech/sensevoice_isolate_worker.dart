import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

/// Trims dead leading/trailing silence (keeping 200ms margin) and normalizes
/// quiet speech amplitude to ~0.85 peak (max 6x gain) for crisp offline ASR.
Float32List trimAndNormalizePcm16(Uint8List pcm16Bytes) {
  final sampleCount = pcm16Bytes.length ~/ 2;
  if (sampleCount < 1600) return Float32List(0);

  final byteData = ByteData.sublistView(pcm16Bytes);
  final raw = Float32List(sampleCount);
  for (var i = 0; i < sampleCount; i++) {
    raw[i] = byteData.getInt16(i * 2, Endian.little) / 32768.0;
  }

  const frameLen = 320; // 20ms @ 16kHz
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

/// Strips SenseVoice rich metadata tags (`<|ja|>`, `<|NEUTRAL|>`, `<|Speech|>`, `<|withitn|>`)
/// collapses stutter loops, and converts ALL-CAPS English transcripts to clean sentence case.
String sanitizeSenseVoiceOutput(String raw) {
  var stripped = raw
      .replaceAll(RegExp(r'<\|[^|>]+\|>'), '')
      .replaceAll(RegExp(r'\[[^\]]*\]'), '')
      .replaceAll(RegExp(r'\([^)]*\)'), '')
      .replaceAllMapped(
        RegExp(r'([\u3040-\u30FF\u4E00-\u9FFF]{2,8}[、,\s]*)\1+'),
        (m) => m.group(1)!,
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (stripped.isEmpty || RegExp(r'^[.。,、?!？！\s]+$').hasMatch(stripped)) {
    return '';
  }

  // SenseVoice-2025-09-09 emits ALL-CAPS for English; normalize to natural sentence case
  // so ML Kit and Qwen2.5 translate English accurately.
  final hasJapanese = RegExp(r'[\u3040-\u30FF\u4E00-\u9FFF]').hasMatch(stripped);
  if (!hasJapanese &&
      stripped.length > 3 &&
      stripped == stripped.toUpperCase() &&
      RegExp(r'[A-Z]').hasMatch(stripped)) {
    stripped = stripped.toLowerCase();
    stripped = stripped.replaceAllMapped(
      RegExp(r"\b(i)(?=\s|'|$)"),
      (_) => 'I',
    );
    stripped = stripped.replaceAllMapped(
      RegExp(r'\b(ai|mmi)\b'),
      (m) => m.group(1)!.toUpperCase(),
    );
    stripped = stripped[0].toUpperCase() + stripped.substring(1);
  }
  return stripped;
}

class _SenseVoiceInitMessage {
  const _SenseVoiceInitMessage({
    required this.mainSendPort,
    required this.modelPath,
    required this.tokensPath,
  });

  final SendPort mainSendPort;
  final String modelPath;
  final String tokensPath;
}

class _SenseVoiceWarmLangRequest {
  const _SenseVoiceWarmLangRequest(this.language);

  final String language;
}

class _SenseVoiceDecodeRequest {
  const _SenseVoiceDecodeRequest({
    required this.id,
    required this.language,
    required this.pcmTransfer,
  });

  final int id;
  final String language;
  final TransferableTypedData pcmTransfer;
}

class _SenseVoiceDecodeResponse {
  const _SenseVoiceDecodeResponse({
    required this.id,
    required this.text,
    this.error,
  });

  final int id;
  final String text;
  final String? error;
}

/// Persistent warm Isolate running FunAudioLLM SenseVoice-Small INT8.
/// Non-autoregressive encoder-only architecture: ~5-15x faster than Whisper
/// with far higher Japanese, English, and JP+EN code-switching accuracy.
void _senseVoiceWorkerEntry(_SenseVoiceInitMessage init) {
  final receivePort = ReceivePort();
  sherpa_onnx.OfflineRecognizer? recognizer;
  String? activeLanguage;

  sherpa_onnx.OfflineRecognizer? ensureRecognizer(String language) {
    if (recognizer != null && activeLanguage == language) {
      return recognizer;
    }
    recognizer?.free();
    recognizer = null;
    activeLanguage = null;
    final config = sherpa_onnx.OfflineRecognizerConfig(
      model: sherpa_onnx.OfflineModelConfig(
        senseVoice: sherpa_onnx.OfflineSenseVoiceModelConfig(
          model: init.modelPath,
          language: language, // Explicit 'ja' or 'en' prevents zh Hanzi misclassification
          useInverseTextNormalization: true,
        ),
        tokens: init.tokensPath,
        numThreads: 4,
        provider: 'cpu',
        debug: false,
      ),
    );
    recognizer = sherpa_onnx.OfflineRecognizer(config);
    activeLanguage = language;
    return recognizer;
  }

  try {
    sherpa_onnx.initBindings();
    ensureRecognizer('ja');
    init.mainSendPort.send(receivePort.sendPort);
  } catch (e) {
    init.mainSendPort.send('INIT_ERROR:$e');
    receivePort.close();
    return;
  }

  receivePort.listen((message) {
    if (message == 'DISPOSE') {
      recognizer?.free();
      recognizer = null;
      activeLanguage = null;
      receivePort.close();
      return;
    }

    if (message is _SenseVoiceWarmLangRequest) {
      try {
        ensureRecognizer(message.language);
      } catch (_) {}
      return;
    }

    if (message is _SenseVoiceDecodeRequest) {
      final pcmBytes = message.pcmTransfer.materialize().asUint8List();
      final samples = trimAndNormalizePcm16(pcmBytes);
      if (samples.length < 1600) {
        init.mainSendPort.send(_SenseVoiceDecodeResponse(id: message.id, text: ''));
        return;
      }

      try {
        final active = ensureRecognizer(message.language);
        if (active == null) {
          init.mainSendPort.send(
            _SenseVoiceDecodeResponse(
              id: message.id,
              text: '',
              error: 'Recognizer unavailable',
            ),
          );
          return;
        }
        final stream = active.createStream();
        try {
          stream.acceptWaveform(samples: samples, sampleRate: 16000);
          active.decode(stream);
          final rawText = active.getResult(stream).text;
          init.mainSendPort.send(
            _SenseVoiceDecodeResponse(
              id: message.id,
              text: sanitizeSenseVoiceOutput(rawText),
            ),
          );
        } finally {
          stream.free();
        }
      } catch (e) {
        init.mainSendPort.send(
          _SenseVoiceDecodeResponse(id: message.id, text: '', error: '$e'),
        );
      }
    }
  });
}

/// Manages a persistent warm SenseVoice-Small INT8 Isolate (zero per-turn reload).
class SenseVoiceIsolateWorker {
  Isolate? _isolate;
  ReceivePort? _receivePort;
  SendPort? _sendPort;
  final Map<int, Completer<String>> _pending = {};
  int _nextId = 1;

  bool get isReady => _sendPort != null;

  Future<bool> start({
    required String modelPath,
    required String tokensPath,
  }) async {
    if (_sendPort != null) return true;
    final readyCompleter = Completer<SendPort?>();
    final receivePort = ReceivePort();
    _receivePort = receivePort;

    receivePort.listen((message) {
      if (message is SendPort) {
        if (!readyCompleter.isCompleted) readyCompleter.complete(message);
        return;
      }
      if (message is String && message.startsWith('INIT_ERROR:')) {
        debugPrint('SenseVoice worker init failed: $message');
        if (!readyCompleter.isCompleted) readyCompleter.complete(null);
        return;
      }
      if (message is _SenseVoiceDecodeResponse) {
        final completer = _pending.remove(message.id);
        if (completer != null && !completer.isCompleted) {
          if (message.error != null) {
            debugPrint('SenseVoice decode error: ${message.error}');
          }
          completer.complete(message.text);
        }
      }
    });

    _isolate = await Isolate.spawn(
      _senseVoiceWorkerEntry,
      _SenseVoiceInitMessage(
        mainSendPort: receivePort.sendPort,
        modelPath: modelPath,
        tokensPath: tokensPath,
      ),
    );

    _sendPort = await readyCompleter.future.timeout(
      const Duration(seconds: 25),
      onTimeout: () => null,
    );
    return _sendPort != null;
  }

  void prewarmLanguage(String language) {
    _sendPort?.send(_SenseVoiceWarmLangRequest(language));
  }

  Future<String> transcribe(
    Uint8List pcm16Bytes, {
    required String language,
  }) async {
    final port = _sendPort;
    if (port == null || pcm16Bytes.length < 3200) return '';

    final id = _nextId++;
    final completer = Completer<String>();
    _pending[id] = completer;

    port.send(
      _SenseVoiceDecodeRequest(
        id: id,
        language: language,
        pcmTransfer: TransferableTypedData.fromList([pcm16Bytes]),
      ),
    );

    return completer.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () => '',
    );
  }

  void dispose() {
    _sendPort?.send('DISPOSE');
    _sendPort = null;
    _receivePort?.close();
    _receivePort = null;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
  }
}
