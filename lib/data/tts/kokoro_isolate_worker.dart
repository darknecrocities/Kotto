import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

class KokoroSynthResponse {
  const KokoroSynthResponse({
    required this.id,
    required this.ok,
    required this.durationMs,
    this.wavBytes,
    this.error,
  });

  final int id;
  final bool ok;
  final int durationMs;
  final Uint8List? wavBytes;
  final String? error;
}

class _WorkerSynthWireResponse {
  const _WorkerSynthWireResponse({
    required this.id,
    required this.ok,
    required this.durationMs,
    this.wavTransfer,
    this.error,
  });

  final int id;
  final bool ok;
  final int durationMs;
  final TransferableTypedData? wavTransfer;
  final String? error;
}

class _WorkerInitMessage {
  const _WorkerInitMessage({
    required this.mainSendPort,
    required this.modelPath,
    required this.voicesPath,
    required this.tokensPath,
  });

  final SendPort mainSendPort;
  final String modelPath;
  final String voicesPath;
  final String tokensPath;
}

class _WorkerSynthRequest {
  const _WorkerSynthRequest({
    required this.id,
    required this.phonemeCodepoints,
    required this.sid,
    required this.speed,
  });

  final int id;
  final List<int> phonemeCodepoints;
  final int sid;
  final double speed;
}

/// Encodes Float32 PCM samples directly into a 16-bit mono WAV byte buffer in RAM
/// (zero disk I/O latency).
Uint8List encodePcmFloat32ToWav(Float32List samples, int sampleRate) {
  final dataLen = samples.length * 2;
  final buffer = Uint8List(44 + dataLen);
  final view = ByteData.view(buffer.buffer);

  // RIFF header
  buffer.setRange(0, 4, const [0x52, 0x49, 0x46, 0x46]); // "RIFF"
  view.setUint32(4, 36 + dataLen, Endian.little);
  buffer.setRange(8, 12, const [0x57, 0x41, 0x56, 0x45]); // "WAVE"

  // fmt chunk
  buffer.setRange(12, 16, const [0x66, 0x6D, 0x74, 0x20]); // "fmt "
  view.setUint32(16, 16, Endian.little); // PCM chunk size
  view.setUint16(20, 1, Endian.little); // PCM format
  view.setUint16(22, 1, Endian.little); // Mono
  view.setUint32(24, sampleRate, Endian.little);
  view.setUint32(28, sampleRate * 2, Endian.little); // Byte rate
  view.setUint16(32, 2, Endian.little); // Block align
  view.setUint16(34, 16, Endian.little); // Bits per sample

  // data chunk
  buffer.setRange(36, 40, const [0x64, 0x61, 0x74, 0x61]); // "data"
  view.setUint32(40, dataLen, Endian.little);

  var offset = 44;
  for (var i = 0; i < samples.length; i++) {
    final clamped = samples[i].clamp(-1.0, 1.0);
    view.setInt16(offset, (clamped * 32767.0).round(), Endian.little);
    offset += 2;
  }
  return buffer;
}

/// Splits Japanese kana into short natural clauses so Chunk 0 starts playing
/// in ~250-450ms while subsequent chunks synthesize in parallel.
List<String> splitKanaForStreaming(String kana) {
  final trimmed = kana.trim();
  if (trimmed.isEmpty) return const [];

  final primary = trimmed
      .split(RegExp(r'(?<=[。？！?!])'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  final chunks = <String>[];
  for (final segment in primary) {
    if (segment.length <= 26) {
      chunks.add(segment);
      continue;
    }
    final commaParts = segment
        .split(RegExp(r'(?<=[、,])'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    for (final part in commaParts) {
      if (part.length <= 26) {
        chunks.add(part);
      } else {
        var rest = part;
        while (rest.length > 26) {
          final spaceIdx = rest.lastIndexOf(' ', 26);
          final cut = spaceIdx >= 10 ? spaceIdx : 26;
          chunks.add(rest.substring(0, cut).trim());
          rest = rest.substring(cut).trim();
        }
        if (rest.isNotEmpty) chunks.add(rest);
      }
    }
  }
  return chunks;
}

/// Long-lived Isolate entry point: loads Kokoro INT8 into memory ONCE
/// so subsequent Japanese utterances synthesize in ~150-350ms.
void _kokoroWorkerEntry(_WorkerInitMessage init) {
  final receivePort = ReceivePort();
  sherpa_onnx.OfflineTts? tts;

  try {
    sherpa_onnx.initBindings();
    final config = sherpa_onnx.OfflineTtsConfig(
      model: sherpa_onnx.OfflineTtsModelConfig(
        kokoro: sherpa_onnx.OfflineTtsKokoroModelConfig(
          model: init.modelPath,
          voices: init.voicesPath,
          tokens: init.tokensPath,
        ),
        numThreads: 4,
        provider: 'cpu',
        debug: false,
      ),
    );
    tts = sherpa_onnx.OfflineTts(config);
    // Tiny 2-codepoint warmup so ONNX execution buffers are hot before the first user utterance.
    try {
      tts.generateWithConfig(
        text: '',
        config: const sherpa_onnx.OfflineTtsGenerationConfig(
          sid: 41,
          speed: 1.0,
          phonemeCodepoints: [
            [43, 43],
          ],
        ),
      );
    } catch (_) {}
    init.mainSendPort.send(receivePort.sendPort);
  } catch (e) {
    init.mainSendPort.send('INIT_ERROR:$e');
    receivePort.close();
    return;
  }

  receivePort.listen((message) {
    if (message == 'DISPOSE') {
      tts?.free();
      tts = null;
      receivePort.close();
      return;
    }

    if (message is _WorkerSynthRequest && tts != null) {
      try {
        final audio = tts!.generateWithConfig(
          text: '',
          config: sherpa_onnx.OfflineTtsGenerationConfig(
            sid: message.sid,
            speed: message.speed,
            phonemeCodepoints: [message.phonemeCodepoints],
          ),
        );
        if (audio.samples.isEmpty || audio.sampleRate <= 0) {
          init.mainSendPort.send(
            _WorkerSynthWireResponse(
              id: message.id,
              ok: false,
              durationMs: 0,
              error: 'Empty audio samples',
            ),
          );
          return;
        }
        final wavBytes = encodePcmFloat32ToWav(audio.samples, audio.sampleRate);
        final durationMs =
            ((audio.samples.length / audio.sampleRate) * 1000).round();
        init.mainSendPort.send(
          _WorkerSynthWireResponse(
            id: message.id,
            ok: true,
            durationMs: durationMs,
            wavTransfer: TransferableTypedData.fromList([wavBytes]),
          ),
        );
      } catch (e) {
        init.mainSendPort.send(
          _WorkerSynthWireResponse(
            id: message.id,
            ok: false,
            durationMs: 0,
            error: '$e',
          ),
        );
      }
    }
  });
}

/// Manages a persistent warm Kokoro ONNX background Isolate.
class KokoroIsolateWorker {
  Isolate? _isolate;
  ReceivePort? _receivePort;
  SendPort? _sendPort;
  final Map<int, Completer<KokoroSynthResponse>> _pending = {};
  int _nextId = 1;

  bool get isReady => _sendPort != null;

  Future<bool> start({
    required String modelPath,
    required String voicesPath,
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
        debugPrint('Kokoro worker init failed: $message');
        if (!readyCompleter.isCompleted) readyCompleter.complete(null);
        return;
      }
      if (message is _WorkerSynthWireResponse) {
        final bytes = message.wavTransfer?.materialize().asUint8List();
        _pending.remove(message.id)?.complete(
              KokoroSynthResponse(
                id: message.id,
                ok: message.ok,
                durationMs: message.durationMs,
                wavBytes: bytes,
                error: message.error,
              ),
            );
      }
    });

    _isolate = await Isolate.spawn(
      _kokoroWorkerEntry,
      _WorkerInitMessage(
        mainSendPort: receivePort.sendPort,
        modelPath: modelPath,
        voicesPath: voicesPath,
        tokensPath: tokensPath,
      ),
    );

    _sendPort = await readyCompleter.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () => null,
    );
    return _sendPort != null;
  }

  Future<KokoroSynthResponse> synthesize({
    required List<int> phonemeCodepoints,
    required int sid,
    required double speed,
  }) async {
    final port = _sendPort;
    if (port == null) {
      return const KokoroSynthResponse(
        id: -1,
        ok: false,
        durationMs: 0,
        error: 'Worker not ready',
      );
    }

    final id = _nextId++;
    final completer = Completer<KokoroSynthResponse>();
    _pending[id] = completer;

    port.send(
      _WorkerSynthRequest(
        id: id,
        phonemeCodepoints: phonemeCodepoints,
        sid: sid,
        speed: speed,
      ),
    );

    return completer.future.timeout(
      const Duration(seconds: 12),
      onTimeout: () => const KokoroSynthResponse(
        id: -1,
        ok: false,
        durationMs: 0,
        error: 'Timeout',
      ),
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
