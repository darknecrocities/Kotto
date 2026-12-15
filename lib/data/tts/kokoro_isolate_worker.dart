import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

class KokoroSynthResponse {
  const KokoroSynthResponse({
    required this.id,
    required this.ok,
    required this.durationMs,
    this.error,
  });

  final int id;
  final bool ok;
  final int durationMs;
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
    required this.outputWavPath,
  });

  final int id;
  final List<int> phonemeCodepoints;
  final int sid;
  final double speed;
  final String outputWavPath;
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
            KokoroSynthResponse(
              id: message.id,
              ok: false,
              durationMs: 0,
              error: 'Empty audio samples',
            ),
          );
          return;
        }
        final ok = sherpa_onnx.writeWave(
          filename: message.outputWavPath,
          samples: audio.samples,
          sampleRate: audio.sampleRate,
        );
        final durationMs =
            ((audio.samples.length / audio.sampleRate) * 1000).round();
        init.mainSendPort.send(
          KokoroSynthResponse(id: message.id, ok: ok, durationMs: durationMs),
        );
      } catch (e) {
        init.mainSendPort.send(
          KokoroSynthResponse(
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
      if (message is KokoroSynthResponse) {
        _pending.remove(message.id)?.complete(message);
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
    required String outputWavPath,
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
        outputWavPath: outputWavPath,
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
