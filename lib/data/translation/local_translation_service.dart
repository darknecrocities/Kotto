import 'package:flutter/foundation.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';

import '../../domain/models/translation_models.dart';
import '../../domain/services/bilingual_clause_pipeline.dart';
import '../../domain/services/bundled_lexicon_translator.dart';
import '../../domain/services/japanese_morph_tokenizer.dart';
import '../../domain/services/japanese_politeness_engine.dart';
import '../../domain/services/japanese_reading_engine.dart';
import 'local_llm_translator.dart';

abstract class KottoTranslator {
  bool get kuromojiReady;
  int get lexiconPhraseCount;
  bool get mlKitModelCached;
  bool get localLlmReady;
  bool get localLlmDownloading;
  double get localLlmDownloadProgress;

  Future<void> initialize();
  Future<bool> checkMlKitLocalCache();
  Future<bool> syncMlKitOfflineModels();
  Future<bool> downloadLocalLlmPack({required ValueChanged<double> onProgress});
  Future<TranslationResult> translate({
    required String input,
    required TranslationDirection direction,
    required PolitenessLevel politenessLevel,
  });
  Future<void> dispose();
}

/// 100% local 2-tier translator:
/// Tier 1: Bundled polite lexicon + compositional engine (works in Airplane Mode on Day 1)
/// Tier 2: Google ML Kit On-Device Translator (cached locally, zero cloud calls at runtime)
/// Every Japanese output passes through JapanesePolitenessEngine + Kuromoji JapaneseReadingEngine.
class LocalTranslationService implements KottoTranslator {
  LocalTranslationService({
    BundledLexiconTranslator? lexicon,
    JapanesePolitenessEngine? politenessEngine,
    JapaneseReadingEngine? readingEngine,
  })  : _lexicon = lexicon ?? BundledLexiconTranslator(),
        _politenessEngine = politenessEngine ?? JapanesePolitenessEngine(),
        _readingEngine = readingEngine ?? JapaneseReadingEngine() {
    _pipeline = BilingualClausePipeline(
      lexicon: _lexicon,
      politenessEngine: _politenessEngine,
    );
  }

  final BundledLexiconTranslator _lexicon;
  final JapanesePolitenessEngine _politenessEngine;
  final JapaneseReadingEngine _readingEngine;
  final LocalLlmTranslator _localLlm = LocalLlmTranslator();
  late final BilingualClausePipeline _pipeline;
  final OnDeviceTranslatorModelManager _modelManager =
      OnDeviceTranslatorModelManager();

  OnDeviceTranslator? _enToJaTranslator;
  OnDeviceTranslator? _jaToEnTranslator;
  bool _mlKitCached = false;

  @override
  bool get kuromojiReady => _readingEngine.isReady;

  @override
  int get lexiconPhraseCount => _lexicon.phraseCount;

  @override
  bool get mlKitModelCached => _mlKitCached;

  @override
  bool get localLlmReady => _localLlm.isReady;

  @override
  bool get localLlmDownloading => _localLlm.isDownloading;

  @override
  double get localLlmDownloadProgress => _localLlm.downloadProgress;

  @override
  Future<void> initialize() async {
    await _lexicon.loadFromAsset();
    await checkMlKitLocalCache();
    Future<void>.delayed(const Duration(milliseconds: 250), () {
      _localLlm.initialize();
    });

    // Defer Kuromoji IPADIC load past first frame so startup never drops 90+ frames.
    Future<void>.delayed(const Duration(milliseconds: 120), () async {
      try {
        final tokenizer = await JapaneseMorphTokenizer.build();
        _politenessEngine.attachTokenizer(tokenizer);
        _readingEngine.attachTokenizer(tokenizer);
        _lexicon.indexHiraganaReadings(
          (ja) => _readingEngine.analyze(ja).ttsKanaText,
        );
      } catch (_) {}
    });
  }

  @override
  Future<bool> checkMlKitLocalCache() async {
    try {
      final hasEn = await _modelManager.isModelDownloaded(
        TranslateLanguage.english.bcpCode,
      );
      final hasJa = await _modelManager.isModelDownloaded(
        TranslateLanguage.japanese.bcpCode,
      );
      _mlKitCached = hasEn && hasJa;
      return _mlKitCached;
    } catch (_) {
      _mlKitCached = false;
      return false;
    }
  }

  @override
  Future<bool> syncMlKitOfflineModels() async {
    try {
      final enOk = await _modelManager.downloadModel(
        TranslateLanguage.english.bcpCode,
        isWifiRequired: false,
      );
      final jaOk = await _modelManager.downloadModel(
        TranslateLanguage.japanese.bcpCode,
        isWifiRequired: false,
      );
      _mlKitCached = enOk && jaOk;
      return _mlKitCached;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> downloadLocalLlmPack({
    required ValueChanged<double> onProgress,
  }) async {
    return _localLlm.downloadAndLoad(onProgress: onProgress);
  }

  @override
  Future<TranslationResult> translate({
    required String input,
    required TranslationDirection direction,
    required PolitenessLevel politenessLevel,
  }) async {
    final cleaned = input.trim();
    if (cleaned.isEmpty) {
      return TranslationResult(
        direction: direction,
        politenessLevel: politenessLevel,
        sourceText: '',
        outputText: '',
        sourceEngine: TranslationSourceEngine.offlineDirect,
      );
    }

    // If user typed Japanese directly in EN->JA mode, enforce polite Japanese + reading locally.
    if (direction == TranslationDirection.enToJa && _containsJapanese(cleaned)) {
      return _buildFinalResult(
        direction: direction,
        politenessLevel: politenessLevel,
        sourceText: cleaned,
        rawOutput: cleaned,
        engine: TranslationSourceEngine.offlineDirect,
        alreadyCuratedPolite: false,
      );
    }

    // Tier 1 (Highest Offline Quality): Qwen2.5-1.5B Local GGUF when installed.
    if (_localLlm.isReady) {
      final normalizedInput = direction == TranslationDirection.jaToEn
          ? _pipeline.normalizeJapaneseInput(cleaned)
          : cleaned;
      final llmOut = await _localLlm.translate(
        input: normalizedInput,
        direction: direction,
        politenessLevel: politenessLevel,
      );
      if (llmOut != null && llmOut.trim().isNotEmpty) {
        return _buildFinalResult(
          direction: direction,
          politenessLevel: politenessLevel,
          sourceText: cleaned,
          japaneseSourceOverride:
              direction == TranslationDirection.jaToEn ? normalizedInput : null,
          rawOutput: llmOut.trim(),
          engine: TranslationSourceEngine.localLlm,
          alreadyCuratedPolite: false,
        );
      }
    }

    if (direction == TranslationDirection.jaToEn) {
      final res = await _pipeline.translateJaToEn(
        input: cleaned,
        fallbackTranslator: _tryMlKitTranslate,
      );
      return _buildFinalResult(
        direction: direction,
        politenessLevel: politenessLevel,
        sourceText: cleaned,
        japaneseSourceOverride: res.normalizedJa,
        rawOutput: res.output,
        engine: res.engine,
        alreadyCuratedPolite: false,
      );
    }

    final res = await _pipeline.translateEnToJa(
      input: cleaned,
      politenessLevel: politenessLevel,
      fallbackTranslator: _tryMlKitTranslate,
    );
    return _buildFinalResult(
      direction: direction,
      politenessLevel: politenessLevel,
      sourceText: cleaned,
      rawOutput: res.output,
      engine: res.engine,
      alreadyCuratedPolite: true,
    );
  }

  TranslationResult _buildFinalResult({
    required TranslationDirection direction,
    required PolitenessLevel politenessLevel,
    required String sourceText,
    String? japaneseSourceOverride,
    required String rawOutput,
    required TranslationSourceEngine engine,
    required bool alreadyCuratedPolite,
  }) {
    if (direction == TranslationDirection.enToJa) {
      final politeJa = alreadyCuratedPolite
          ? rawOutput
          : _politenessEngine.enforce(rawOutput, politenessLevel);
      final reading = _readingEngine.analyze(politeJa);
      return TranslationResult(
        direction: direction,
        politenessLevel: politenessLevel,
        sourceText: sourceText,
        outputText: politeJa,
        japaneseReading: reading,
        sourceEngine: engine,
        politenessEnforced: true,
      );
    }

    // Japanese -> English: compute reading on either native Japanese or Romaji-converted Hiragana.
    final jaSource = japaneseSourceOverride ?? sourceText;
    final sourceReading =
        _containsJapanese(jaSource) ? _readingEngine.analyze(jaSource) : null;
    return TranslationResult(
      direction: direction,
      politenessLevel: politenessLevel,
      sourceText: sourceText,
      outputText: rawOutput,
      japaneseReading: sourceReading,
      sourceEngine: engine,
      politenessEnforced: false,
    );
  }

  Future<String?> _tryMlKitTranslate(
    String input,
    TranslationDirection direction,
  ) async {
    try {
      if (!_mlKitCached) {
        var cached = await checkMlKitLocalCache();
        if (!cached) {
          cached = await syncMlKitOfflineModels();
        }
        if (!cached) return null;
      }

      if (direction == TranslationDirection.enToJa) {
        _enToJaTranslator ??= OnDeviceTranslator(
          sourceLanguage: TranslateLanguage.english,
          targetLanguage: TranslateLanguage.japanese,
        );
        return await _enToJaTranslator!.translateText(input);
      } else {
        _jaToEnTranslator ??= OnDeviceTranslator(
          sourceLanguage: TranslateLanguage.japanese,
          targetLanguage: TranslateLanguage.english,
        );
        return await _jaToEnTranslator!.translateText(input);
      }
    } catch (e) {
      debugPrint('Kotto ML Kit translate error: $e');
      return null;
    }
  }

  bool _containsJapanese(String text) {
    return RegExp(r'[\u3040-\u30FF\u4E00-\u9FFF]').hasMatch(text);
  }

  @override
  Future<void> dispose() async {
    await _localLlm.dispose();
    await _enToJaTranslator?.close();
    await _jaToEnTranslator?.close();
    _enToJaTranslator = null;
    _jaToEnTranslator = null;
  }
}
