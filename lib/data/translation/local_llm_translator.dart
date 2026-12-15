import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:llama_flutter_android/llama_flutter_android.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/models/translation_models.dart';

/// Pure-Dart prompt builder and response cleaner for Qwen2.5-1.5B-Instruct
/// bilingual translation (testable on desktop without Android JNI).
class LocalLlmPromptBuilder {
  static String systemPrompt({
    required TranslationDirection direction,
    required PolitenessLevel politenessLevel,
  }) {
    if (direction == TranslationDirection.enToJa) {
      if (politenessLevel == PolitenessLevel.formalKeigo) {
        return 'You are a professional Japanese interpreter. Translate the English text into natural, respectful Japanese Keigo (敬語・謙譲語・尊敬語). Output ONLY the Japanese translation. No Romaji, no English, no explanations.';
      }
      return 'You are a professional Japanese interpreter. Translate the English text into natural, polite Japanese (丁寧語 です・ます). Output ONLY the Japanese translation. No Romaji, no English, no explanations.';
    }
    return 'You are a professional Japanese-to-English interpreter. Translate the Japanese text (which may contain minor speech-to-text typos or phonetic errors) into natural, accurate English. Output ONLY the English translation. No Japanese, no explanations.';
  }

  static String cleanOutput(String raw) {
    final cleaned = raw
        .replaceAll('<|im_end|>', '')
        .replaceAll('<|endoftext|>', '')
        .trim();
    final lines = cleaned
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return '';
    var text = lines.first;
    if ((text.startsWith('"') && text.endsWith('"')) ||
        (text.startsWith('「') && text.endsWith('」'))) {
      text = text.substring(1, text.length - 1).trim();
    }
    return text;
  }
}

/// 100% local on-device LLM translator powered by `llama.cpp` (Vulkan GPU / ARM64 NEON)
/// running Qwen2.5-1.5B-Instruct Q4_K_M GGUF (~986 MB).
/// Downloads once on-device inside Offline Engines and runs fully offline thereafter.
class LocalLlmTranslator {
  static const String modelFileName = 'qwen2.5-1.5b-instruct-q4_k_m.gguf';
  static const String modelDownloadUrl =
      'https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf';
  static const int _minValidBytes = 500 * 1024 * 1024; // >500 MB sanity check

  LlamaController? _controller;
  bool _loaded = false;
  bool _loading = false;
  bool _downloading = false;
  double _downloadProgress = 0.0;
  String? _modelPath;
  HttpClient? _activeHttpClient;

  bool get isReady => _loaded;
  bool get isLoading => _loading;
  bool get isDownloading => _downloading;
  double get downloadProgress => _downloadProgress;
  bool get isDownloaded {
    final path = _modelPath;
    if (path == null) return false;
    final f = File(path);
    return f.existsSync() && f.lengthSync() >= _minValidBytes;
  }

  Future<void> initialize() async {
    if (!Platform.isAndroid) return;
    try {
      final supportDir = await getApplicationSupportDirectory();
      final dir = Directory(p.join(supportDir.path, 'llm'));
      await dir.create(recursive: true);
      _modelPath = p.join(dir.path, modelFileName);
      if (isDownloaded) {
        await loadModel();
      }
    } catch (e) {
      debugPrint('Kotto LocalLLM init check skipped: $e');
    }
  }

  Future<bool> loadModel() async {
    if (!Platform.isAndroid || _loaded || _loading) return _loaded;
    if (!isDownloaded || _modelPath == null) return false;

    _loading = true;
    try {
      _controller ??= LlamaController();
      int? gpuLayers;
      try {
        final gpu = await _controller!.detectGpu();
        if (gpu.vulkanSupported && gpu.recommendedGpuLayers > 0) {
          gpuLayers = gpu.recommendedGpuLayers;
        }
      } catch (_) {}

      await _controller!.loadModel(
        modelPath: _modelPath!,
        threads: 4,
        contextSize: 1024,
        gpuLayers: gpuLayers,
      );
      _loaded = true;
      debugPrint(
        'Kotto Qwen2.5-1.5B local GGUF ready (gpuLayers=${gpuLayers ?? 0}).',
      );
      return true;
    } catch (e) {
      debugPrint('Kotto LocalLLM load failed: $e');
      _loaded = false;
      return false;
    } finally {
      _loading = false;
    }
  }

  Future<bool> downloadAndLoad({
    required ValueChanged<double> onProgress,
  }) async {
    if (!Platform.isAndroid || _downloading) return false;
    await initialize();
    if (isDownloaded) {
      onProgress(1.0);
      return loadModel();
    }
    final targetPath = _modelPath;
    if (targetPath == null) return false;

    _downloading = true;
    _downloadProgress = 0.0;
    onProgress(0.0);

    final partFile = File('$targetPath.part');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    _activeHttpClient = client;

    try {
      final req = await client.getUrl(Uri.parse(modelDownloadUrl));
      final res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        debugPrint('LocalLLM download HTTP ${res.statusCode}');
        return false;
      }

      final totalBytes = res.contentLength;
      var received = 0;
      final sink = partFile.openWrite();

      await for (final chunk in res) {
        sink.add(chunk);
        received += chunk.length;
        if (totalBytes > 0) {
          _downloadProgress = (received / totalBytes).clamp(0.0, 0.99);
          onProgress(_downloadProgress);
        }
      }
      await sink.flush();
      await sink.close();

      if (await partFile.length() < _minValidBytes) {
        await partFile.delete();
        return false;
      }

      await partFile.rename(targetPath);
      _downloadProgress = 1.0;
      onProgress(1.0);
      return await loadModel();
    } catch (e) {
      debugPrint('LocalLLM download failed: $e');
      try {
        if (await partFile.exists()) await partFile.delete();
      } catch (_) {}
      return false;
    } finally {
      client.close(force: true);
      _activeHttpClient = null;
      _downloading = false;
    }
  }

  Future<String?> translate({
    required String input,
    required TranslationDirection direction,
    required PolitenessLevel politenessLevel,
  }) async {
    if (!_loaded || _controller == null) return null;
    final trimmed = input.trim();
    if (trimmed.isEmpty) return '';

    final sys = LocalLlmPromptBuilder.systemPrompt(
      direction: direction,
      politenessLevel: politenessLevel,
    );

    final buffer = StringBuffer();
    final completer = Completer<String?>();
    StreamSubscription<String>? sub;

    try {
      final sw = Stopwatch()..start();
      sub = _controller!
          .generateChat(
            messages: [
              ChatMessage(role: 'system', content: sys),
              ChatMessage(role: 'user', content: trimmed),
            ],
            template: 'chatml',
            maxTokens: 220,
            temperature: 0.1,
            topP: 0.85,
            repeatPenalty: 1.08,
          )
          .listen(
            (token) => buffer.write(token),
            onDone: () {
              sw.stop();
              final cleaned = LocalLlmPromptBuilder.cleanOutput(buffer.toString());
              debugPrint(
                'Kotto Qwen2.5-1.5B (${direction.name}, ${sw.elapsedMilliseconds}ms): "$cleaned"',
              );
              if (!completer.isCompleted) {
                completer.complete(cleaned.isEmpty ? null : cleaned);
              }
            },
            onError: (Object err) {
              debugPrint('Kotto Qwen2.5-1.5B error: $err');
              if (!completer.isCompleted) completer.complete(null);
            },
          );

      return await completer.future.timeout(
        const Duration(seconds: 25),
        onTimeout: () async {
          await _controller?.stop();
          await sub?.cancel();
          final partial = LocalLlmPromptBuilder.cleanOutput(buffer.toString());
          return partial.isEmpty ? null : partial;
        },
      );
    } catch (e) {
      debugPrint('Kotto Qwen2.5-1.5B exception: $e');
      await sub?.cancel();
      return null;
    }
  }

  Future<void> dispose() async {
    _activeHttpClient?.close(force: true);
    _activeHttpClient = null;
    _loaded = false;
    try {
      await _controller?.dispose();
    } catch (_) {}
    _controller = null;
  }
}
