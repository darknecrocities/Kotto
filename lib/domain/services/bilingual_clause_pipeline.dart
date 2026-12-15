import '../models/translation_models.dart';
import 'bundled_lexicon_translator.dart';
import 'clause_segmenter.dart';
import 'japanese_politeness_engine.dart';
import 'kana_romaji_converter.dart';

typedef ClauseFallbackTranslator = Future<String?> Function(
  String clause,
  TranslationDirection direction,
);

/// Pure-Dart clause-level bilingual semantic pipeline.
/// Fixes multi-sentence ML Kit hallucinations, Japanese social idioms,
/// self-introductions, ASR slips, and Romaji JP -> EN inputs.
class BilingualClausePipeline {
  BilingualClausePipeline({
    required BundledLexiconTranslator lexicon,
    required JapanesePolitenessEngine politenessEngine,
  })  : _lexicon = lexicon,
        _politenessEngine = politenessEngine;

  final BundledLexiconTranslator _lexicon;
  final JapanesePolitenessEngine _politenessEngine;

  static const Map<String, String> _jaIdiomToEn = {
    'おはようございます': 'Good morning.',
    'おはよう': 'Good morning.',
    'こんにちは': 'Hello.',
    'こんばんは': 'Good evening.',
    'おやすみなさい': 'Good night.',
    'みなさん': 'everyone',
    '皆様': 'everyone',
    'みなさま': 'everyone',
    'はじめまして': 'Nice to meet you.',
    '初めまして': 'Nice to meet you.',
    'よろしくお願いします': 'Nice to meet you.',
    'よろしくお願いいたします': 'Nice to meet you.',
    'よろしくおねがいします': 'Nice to meet you.',
    'よろしくおねがいいたします': 'Nice to meet you.',
    'ありがとうございます': 'Thank you very much.',
    '誠にありがとうございます': 'Thank you very much.',
    'ありがとう': 'Thank you.',
    'すみません': 'Excuse me.',
    '恐れ入ります': 'Excuse me.',
    '申し訳ありません': 'I am very sorry.',
    '申し訳ございません': 'I am very sorry.',
    '誠に申し訳ございません': 'I am very sorry.',
    'お疲れ様です': 'Thank you for your hard work.',
    'お疲れ様でした': 'Thank you for your hard work.',
    'お疲れ様でございます': 'Thank you for your hard work.',
    'いただきます': 'Thank you for the meal.',
    'ごちそうさまでした': 'Thank you for the delicious meal.',
    '失礼します': 'Excuse me.',
    '失礼いたします': 'Excuse me.',
    'お待たせしました': 'Thank you for waiting.',
    '大変お待たせいたしました': 'Thank you for waiting.',
    'かしこまりました': 'Certainly.',
    '承知いたしました': 'Understood.',
    '承知しました': 'Understood.',
    'わかりました': 'I understand.',
    'わかりません': 'I do not understand.',
    '大丈夫です': 'It is okay.',
    'どういたしまして': 'You are welcome.',
    'とんでもございません': 'You are welcome.',
    'お元気ですか': 'How are you?',
    'お変わりございませんでしょうか': 'How are you?',
    'また会いましょう': 'See you again.',
    'またお会いしましょう': 'See you again.',
    'お気をつけください': 'Please take care.',
    'おかいけいおねがいします': 'Check please.',
    'おかいけいをおねがいします': 'Check please.',
    'お会計お願いします': 'Check please.',
    'お会計をお願いします': 'Check please.',
  };

  static const Map<String, (String polite, String keigo)> _enIdiomToJa = {
    'good morning everyone': ('おはようございます、みなさん。', 'おはようございます、皆様。'),
    'hello everyone': ('こんにちは、みなさん。', 'こんにちは、皆様。'),
    'good evening everyone': ('こんばんは、みなさん。', 'こんばんは、皆様。'),
    'everyone': ('みなさん', '皆様'),
    'nice to meet you everyone': ('みなさん、よろしくお願いします。', '皆様、よろしくお願いいたします。'),
    'nice to meet you all': ('みなさん、よろしくお願いします。', '皆様、よろしくお願いいたします。'),
    'nice to meeting you all': ('みなさん、よろしくお願いします。', '皆様、よろしくお願いいたします。'),
    'nice to meeting you everyone': ('みなさん、よろしくお願いします。', '皆様、よろしくお願いいたします。'),
    'nice to meeting you': ('よろしくお願いします。', 'よろしくお願いいたします。'),
    'nice to meet you': ('よろしくお願いします。', 'よろしくお願いいたします。'),
    'good to meet you': ('お会いできて嬉しいです。よろしくお願いします。', 'お目にかかれて光栄です。よろしくお願いいたします。'),
    'glad to meet you': ('お会いできて嬉しいです。よろしくお願いします。', 'お目にかかれて光栄です。よろしくお願いいたします。'),
    'good to see you': ('お会いできて嬉しいです。', 'お目にかかれて光栄です。'),
    'pleased to meet you': ('はじめまして。よろしくお願いします。', 'はじめまして。よろしくお願いいたします。'),
    'good morning': ('おはようございます。', 'おはようございます。'),
    'good afternoon': ('こんにちは。', 'こんにちは。'),
    'good evening': ('こんばんは。', 'こんばんは。'),
    'good night': ('おやすみなさい。', 'おやすみなさいませ。'),
    'hello': ('こんにちは。', 'こんにちは。'),
    'hi': ('こんにちは。', 'こんにちは。'),
    'thank you very much': ('ありがとうございます。', '誠にありがとうございます。'),
    'thank you': ('ありがとうございます。', '誠にありがとうございます。'),
    'thanks': ('ありがとうございます。', '誠にありがとうございます。'),
    'excuse me': ('すみません。', '恐れ入ります。'),
    'i am sorry': ('申し訳ありません。', '誠に申し訳ございません。'),
    'sorry': ('申し訳ありません。', '誠に申し訳ございません。'),
    'please': ('お願いします。', 'お願いいたします。'),
  };

  /// Normalizes common Japanese Whisper/ASR slips before clause translation.
  String normalizeJapaneseInput(String raw) {
    var text = raw.trim();
    if (text.isEmpty) return '';

    // Convert Romaji Japanese input into Hiragana cleanly.
    if (!_containsJapanese(text) && RegExp(r'[a-zA-Z]').hasMatch(text)) {
      text = KanaRomajiConverter.romajiToHiragana(text);
    }

    final normalized = text
        .replaceAll('みんなさん', 'みなさん')
        .replaceAll('みんなさま', 'みなさま')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    // Collapse immediate Whisper stutter loops (e.g., "私は、私は、アロン..." -> "私は、アロン...")
    return normalized.replaceAllMapped(
      RegExp(r'([\u3040-\u30FF\u4E00-\u9FFF]{2,8}[、,\s]*)\1+'),
      (m) => m.group(1)!,
    );
  }

  /// Translates Japanese (Kanji, Kana, or Romaji) into natural, accurate English
  /// clause-by-clause, preventing ML Kit cross-sentence hallucinations.
  Future<({String output, TranslationSourceEngine engine, String normalizedJa})>
      translateJaToEn({
    required String input,
    required ClauseFallbackTranslator fallbackTranslator,
  }) async {
    final normalizedJa = normalizeJapaneseInput(input);
    if (normalizedJa.isEmpty) {
      return (
        output: '',
        engine: TranslationSourceEngine.offlineDirect,
        normalizedJa: '',
      );
    }

    final clauses = _splitJapaneseClauses(normalizedJa);
    final translatedClauses = <String>[];
    var usedMlKit = false;

    for (final clause in clauses) {
      final resolved = _resolveJapaneseClauseToEn(clause);
      if (resolved != null) {
        translatedClauses.add(resolved);
        continue;
      }

      final mlResult = await fallbackTranslator(
        clause,
        TranslationDirection.jaToEn,
      );
      if (mlResult != null && mlResult.trim().isNotEmpty) {
        usedMlKit = true;
        translatedClauses.add(mlResult.trim());
      } else {
        throw StateError(
          'Phrase is outside the bundled offline lexicon and the on-device ML Kit pack is not cached yet.',
        );
      }
    }

    final polished = _polishEnglishClauses(translatedClauses);
    return (
      output: polished,
      engine: usedMlKit
          ? TranslationSourceEngine.mlKitOnDevice
          : TranslationSourceEngine.bundledLexicon,
      normalizedJa: normalizedJa,
    );
  }

  /// Translates English into accurate, mandatory polite/Keigo Japanese
  /// clause-by-clause.
  Future<({String output, TranslationSourceEngine engine})> translateEnToJa({
    required String input,
    required PolitenessLevel politenessLevel,
    required ClauseFallbackTranslator fallbackTranslator,
  }) async {
    final trimmed = input.trim();
    if (trimmed.isEmpty) {
      return (output: '', engine: TranslationSourceEngine.offlineDirect);
    }

    // Fast path: full sentence exact/compositional hit in bundled lexicon
    final fullHit = _lexicon.translate(
      input: trimmed,
      direction: TranslationDirection.enToJa,
      politenessLevel: politenessLevel,
    );
    if (fullHit != null) {
      return (
        output: fullHit,
        engine: TranslationSourceEngine.bundledLexicon,
      );
    }

    final clauses = _splitEnglishClauses(trimmed);
    final translatedClauses = <String>[];
    var usedMlKit = false;

    void addUniqueClause(String ja) {
      final clean = ja.trim();
      if (clean.isEmpty) return;
      if (translatedClauses.isNotEmpty) {
        final prev = translatedClauses.last;
        if (prev.endsWith(clean)) return;
        if ((prev == 'すみません。' && clean.startsWith('すみません、')) ||
            (prev == '恐れ入ります。' && clean.startsWith('恐れ入りますが、'))) {
          translatedClauses.removeLast();
        }
      }
      translatedClauses.add(clean);
    }

    for (final clause in clauses) {
      final resolved = _resolveEnglishClauseToJa(clause, politenessLevel);
      if (resolved != null) {
        addUniqueClause(resolved);
        continue;
      }

      final mlResult = await fallbackTranslator(
        clause,
        TranslationDirection.enToJa,
      );
      if (mlResult != null && mlResult.trim().isNotEmpty) {
        usedMlKit = true;
        addUniqueClause(
          _politenessEngine.enforce(mlResult.trim(), politenessLevel),
        );
      } else {
        throw StateError(
          'Phrase is outside the bundled offline lexicon and the on-device ML Kit pack is not cached yet.',
        );
      }
    }

    final joined = translatedClauses
        .join('')
        .replaceAll('。。', '。')
        .replaceAll('？？', '？')
        .trim();
    return (
      output: joined,
      engine: usedMlKit
          ? TranslationSourceEngine.mlKitOnDevice
          : TranslationSourceEngine.bundledLexicon,
    );
  }

  List<String> _splitJapaneseClauses(String text) {
    return ClauseSegmenter.splitJapanese(
      text,
      resolvesDirectly: (s) => _resolveJapaneseClauseToEn(s) != null,
      isKnownClause: _isKnownJapaneseClause,
    );
  }

  List<String> _splitEnglishClauses(String text) {
    return ClauseSegmenter.splitEnglish(
      text,
      isKnownIdiom: (p) => _enIdiomToJa.containsKey(_normEn(p)),
    );
  }

  bool _isKnownJapaneseClause(String clause) {
    final clean = _stripJaPunct(clause);
    if (_jaIdiomToEn.containsKey(clean)) return true;
    if (_tryParseJapaneseSelfIntro(clean) != null) return true;
    return _lexicon.translate(
          input: clause,
          direction: TranslationDirection.jaToEn,
          politenessLevel: PolitenessLevel.polite,
        ) !=
        null;
  }

  String? _resolveJapaneseClauseToEn(String clause) {
    final clean = _stripJaPunct(clause);
    if (clean.isEmpty) return null;

    final direct = _jaIdiomToEn[clean];
    if (direct != null) return direct;

    // Hiragana-normalized idiom lookup
    final asHira = KanaRomajiConverter.katakanaToHiragana(clean);
    final hiraDirect = _jaIdiomToEn[asHira];
    if (hiraDirect != null) return hiraDirect;

    // Self-introduction pattern: 私は[Name](です|と申します|と言います|さん)
    final intro = _tryParseJapaneseSelfIntro(clean);
    if (intro != null) return intro;

    // Curated lexicon lookup (supports Kanji, Hiragana, and Romaji)
    final lexHit = _lexicon.translate(
      input: clause,
      direction: TranslationDirection.jaToEn,
      politenessLevel: PolitenessLevel.polite,
    );
    if (lexHit != null) return lexHit;

    return null;
  }

  static const Set<String> _nonNameRoleWords = {
    'エンジニア', 'インターン', 'デザイナー', 'プログラマー', 'マネージャー',
    'ディレクター', 'スタッフ', 'メンバー', 'リーダー', 'ビジネス', 'ホテル',
    'レストラン', 'タクシー', 'フィリピン', 'アメリカ', 'イギリス', 'カナダ',
    'だいじょうぶ', 'げんき', 'がくせい', 'かいしゃいん', 'にほんじん',
  };

  String? _tryParseJapaneseSelfIntro(String clean) {
    final normalized = clean.replaceAll(RegExp(r'[、,\s]'), '');
    final explicitNamePatterns = [
      RegExp(r'^(?:私|わたし|僕|ぼく)の(?:名前|なまえ)は(.+?)(?:と申します|ともうします|と言います|といいます|です)$'),
      RegExp(r'^(?:私|わたし|僕|ぼく)は(.+?)(?:と申します|ともうします|と言います|といいます|さん)$'),
      RegExp(r'^(.+?)(?:と申します|ともうします)$'),
    ];

    for (final pattern in explicitNamePatterns) {
      final match = pattern.firstMatch(normalized);
      if (match != null) {
        var rawName = match.group(1)!.trim();
        if (rawName.endsWith('さん') && rawName.length > 2) {
          rawName = rawName.substring(0, rawName.length - 2);
        }
        if (rawName.isEmpty || rawName.length > 18) continue;
        return 'I am ${_romanizeName(rawName)}.';
      }
    }

    // For "私は<X>です", ONLY treat <X> as a person's name when it is a short
    // pure Katakana/ASCII proper name (NOT Kanji/role words like 学生/元気/エンジニア).
    final copulaMatch = RegExp(r'^(?:私|わたし|僕|ぼく)は(.+?)です$').firstMatch(normalized);
    if (copulaMatch != null) {
      var rawName = copulaMatch.group(1)!.trim();
      if (rawName.endsWith('さん') && rawName.length > 2) {
        rawName = rawName.substring(0, rawName.length - 2);
      }
      final isPureNameScript =
          RegExp(r'^[\u30A0-\u30FFー]{2,10}$').hasMatch(rawName) ||
          RegExp(r'^[a-zA-Z]{2,12}$').hasMatch(rawName) ||
          RegExp(r'^[あ-ん]{2,6}$').hasMatch(rawName);
      final isRoleWord = _nonNameRoleWords.any((w) => rawName.contains(w));
      if (isPureNameScript && !isRoleWord) {
        return 'I am ${_romanizeName(rawName)}.';
      }
    }
    return null;
  }

  String _romanizeName(String rawName) {
    if (RegExp(r'^[a-zA-Z\s]+$').hasMatch(rawName)) {
      return _capitalize(rawName.trim());
    }
    final romaji = KanaRomajiConverter.formatSentenceRomaji(
      KanaRomajiConverter.hiraganaToRomaji(rawName),
    );
    return romaji.isEmpty ? rawName : romaji;
  }

  String? _resolveEnglishClauseToJa(String clause, PolitenessLevel level) {
    final norm = _normEn(clause);
    final exactIdiom = _enIdiomToJa[norm];
    if (exactIdiom != null) {
      return level == PolitenessLevel.formalKeigo
          ? exactIdiom.$2
          : exactIdiom.$1;
    }

    return _lexicon.translate(
      input: clause,
      direction: TranslationDirection.enToJa,
      politenessLevel: level,
    );
  }

  /// Merges clauses cleanly into natural English and strips duplicate ML Kit hallucinations.
  String _polishEnglishClauses(List<String> clauses) {
    final merged = <String>[];

    for (var raw in clauses) {
      var piece = raw.trim();
      if (piece.isEmpty) continue;

      // Merge vocative "everyone" cleanly into preceding greeting ("Good morning." + "everyone" -> "Good morning, everyone.")
      if (piece.toLowerCase() == 'everyone' && merged.isNotEmpty) {
        final prev = merged.removeLast().replaceAll(RegExp(r'[.!]+$'), '');
        merged.add('$prev, everyone.');
        continue;
      }

      // Deduplicate repeated trailing phrases (e.g., "Thank you, ..., thank you.")
      piece = _deduplicateEnglishPhrase(piece);
      piece = piece.replaceAllMapped(
        RegExp(r"\b(i)(?=\s|'|$)"),
        (_) => 'I',
      );
      piece = _capitalize(piece);
      if (!RegExp(r'[.?!]$').hasMatch(piece)) {
        final isQuestion = RegExp(
          r'^(?:Can|Could|Do|Does|Did|Is|Are|Where|What|When|Who|How|May|Would|Will|Excuse me,?\s+(?:where|how|can|could|is))\b',
        ).hasMatch(piece);
        piece = isQuestion ? '$piece?' : '$piece.';
      }

      if (merged.isEmpty || merged.last.toLowerCase() != piece.toLowerCase()) {
        merged.add(piece);
      }
    }

    return merged.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  String _deduplicateEnglishPhrase(String text) {
    final dupThankYou = RegExp(
      r'^thank you,\s*(.+?),\s*thank you\.?$',
      caseSensitive: false,
    ).firstMatch(text);
    if (dupThankYou != null) {
      return '${dupThankYou.group(1)!.trim()}, thank you.';
    }
    return text;
  }

  String _stripJaPunct(String text) {
    return text.replaceAll(RegExp(r'[。？！?!、,\s]'), '').trim();
  }

  String _normEn(String text) {
    return text
        .toLowerCase()
        .replaceAll(RegExp(r"['’]"), ' ')
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  bool _containsJapanese(String text) {
    return RegExp(r'[\u3040-\u30FF\u4E00-\u9FFF]').hasMatch(text);
  }

  String _capitalize(String s) {
    if (s.isEmpty) return s;
    return s[0].toUpperCase() + s.substring(1);
  }
}
