import 'package:google_mlkit_translation/google_mlkit_translation.dart';

import '../../domain/models/translation_models.dart';
import '../../domain/services/bundled_lexicon_translator.dart';
import '../../domain/services/japanese_morph_tokenizer.dart';
import '../../domain/services/japanese_politeness_engine.dart';
import '../../domain/services/japanese_reading_engine.dart';
import '../../domain/services/kana_romaji_converter.dart';

abstract class KottoTranslator {
  bool get kuromojiReady;
  int get lexiconPhraseCount;
  bool get mlKitModelCached;

  Future<void> initialize();
  Future<bool> checkMlKitLocalCache();
  Future<bool> syncMlKitOfflineModels();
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
        _readingEngine = readingEngine ?? JapaneseReadingEngine();

  final BundledLexiconTranslator _lexicon;
  final JapanesePolitenessEngine _politenessEngine;
  final JapaneseReadingEngine _readingEngine;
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
  Future<void> initialize() async {
    await _lexicon.loadFromAsset();
    await checkMlKitLocalCache();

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

    // In Japanese -> English mode, convert Romaji Japanese (e.g. "eki wa doko desu ka")
    // into Hiragana so both the bundled lexicon and ML Kit ja->en translate it accurately.
    final isRomajiJaInput = direction == TranslationDirection.jaToEn &&
        !_containsJapanese(cleaned) &&
        RegExp(r'[a-zA-Z]').hasMatch(cleaned);
    final effectiveInput = isRomajiJaInput
        ? KanaRomajiConverter.romajiToHiragana(cleaned)
        : cleaned;

    // Tier 1: Bundled Zero-Network Polite Lexicon & Compositional Engine
    final lexiconHit = _lexicon.translate(
      input: effectiveInput,
      direction: direction,
      politenessLevel: politenessLevel,
    );
    if (lexiconHit != null) {
      return _buildFinalResult(
        direction: direction,
        politenessLevel: politenessLevel,
        sourceText: cleaned,
        japaneseSourceOverride: isRomajiJaInput ? effectiveInput : null,
        rawOutput: lexiconHit,
        engine: TranslationSourceEngine.bundledLexicon,
        alreadyCuratedPolite: direction == TranslationDirection.enToJa,
      );
    }

    // If user typed Japanese directly in EN->JA mode, enforce polite Japanese + reading locally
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

    // Tier 2: ML Kit On-Device Translator (100% local once cached on device)
    final mlKitOutput = await _tryMlKitTranslate(effectiveInput, direction);
    if (mlKitOutput != null && mlKitOutput.trim().isNotEmpty) {
      return _buildFinalResult(
        direction: direction,
        politenessLevel: politenessLevel,
        sourceText: cleaned,
        japaneseSourceOverride: isRomajiJaInput ? effectiveInput : null,
        rawOutput: mlKitOutput.trim(),
        engine: TranslationSourceEngine.mlKitOnDevice,
        alreadyCuratedPolite: false,
      );
    }

    throw StateError(
      direction == TranslationDirection.enToJa
          ? 'Phrase is outside the bundled offline lexicon and the on-device ML Kit pack is not cached yet. Open Offline Engines to cache the 30 MB local pack once.'
          : 'Sentence is outside the bundled offline lexicon and the on-device ML Kit pack is not cached yet. Open Offline Engines to cache the 30 MB local pack once.',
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
        final cached = await checkMlKitLocalCache();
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
    } catch (_) {
      return null;
    }
  }

  bool _containsJapanese(String text) {
    return RegExp(r'[\u3040-\u30FF\u4E00-\u9FFF]').hasMatch(text);
  }

  @override
  Future<void> dispose() async {
    await _enToJaTranslator?.close();
    await _jaToEnTranslator?.close();
    _enToJaTranslator = null;
    _jaToEnTranslator = null;
  }
}
