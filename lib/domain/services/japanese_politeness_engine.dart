import '../models/translation_models.dart';
import 'japanese_morph_tokenizer.dart';

/// Deterministic, idempotent Japanese politeness enforcer.
/// Guarantees every Japanese output meets at least Teineigo (です/ます),
/// with optional elevation to Formal Keigo (敬語).
class JapanesePolitenessEngine {
  JapanesePolitenessEngine({JapaneseMorphTokenizer? tokenizer})
      : _tokenizer = tokenizer;

  JapaneseMorphTokenizer? _tokenizer;

  static const Map<String, String> _politeLexicalMap = {
    'ありがとう': 'ありがとうございます',
    'ありがと': 'ありがとうございます',
    'どうも': 'ありがとうございます',
    'ごめん': 'すみません',
    'ごめんね': 'すみません',
    'ごめんなさい': '申し訳ありません',
    'すまん': 'すみません',
    '悪い': 'すみません',
    'おはよう': 'おはようございます',
    'おやすみ': 'おやすみなさい',
    'じゃね': '失礼します',
    'じゃあね': '失礼します',
    'バイバイ': '失礼します',
    'ばいばい': '失礼します',
    'またね': 'またお会いしましょう',
    'うん': 'はい',
    'ううん': 'いいえ',
    'いいよ': '大丈夫です',
    'いいぞ': '大丈夫です',
    'だめ': '難しいです',
    'ダメ': '難しいです',
    'わかった': 'わかりました',
    '了解': '承知しました',
    'りょうかい': '承知しました',
    'ちょっと待って': '少々お待ちください',
    '待って': 'お待ちください',
    'よろしく': 'よろしくお願いします',
    'おねがい': 'お願いします',
    'お願い': 'お願いします',
    '助けて': '助けてください',
    '教えて': '教えてください',
    '見せて': '見せてください',
    'これちょうだい': 'これをください',
    'ちょうだい': 'ください',
    '大丈夫': '大丈夫です',
  };

  static const Map<String, String> _keigoUpgrades = {
    'ありがとうございます': '誠にありがとうございます',
    'すみません': '恐れ入ります',
    '申し訳ありません': '誠に申し訳ございません',
    'わかりました': 'かしこまりました',
    '承知しました': '承知いたしました',
    'よろしくお願いします': 'よろしくお願いいたします',
    'お願いします': 'お願いいたします',
    '失礼します': '失礼いたします',
    '少々お待ちください': '少々お待ちいただけますでしょうか',
    'お待ちください': 'お待ちいただけますでしょうか',
    '教えてください': '教えていただけますでしょうか',
    '見せてください': '見せていただけますでしょうか',
    '助けてください': 'お力添えいただけますでしょうか',
    '大丈夫です': '差し支えございません',
    '難しいです': '恐れ入りますが、難しい状況でございます',
    'いらないです': '結構でございます',
    'いりません': '結構でございます',
    'わかりません': '存じ上げません',
    '知っています': '存じております',
    '食べます': 'いただきます',
    '見ます': '拝見いたします',
    '聞きます': '伺います',
    '行きます': '参ります',
    '来ます': '参ります',
    'います': 'おります',
    'あります': 'ございます',
  };

  static const List<String> _alreadyPoliteEndings = [
    'ございません',
    'ございます',
    'いたしました',
    'いたします',
    'いただけますでしょうか',
    'いただけますか',
    'でしょうか',
    'でしょう',
    'ませんでした',
    'ありませんでした',
    'ではありませんでした',
    'ありません',
    'ではありません',
    'ましたか',
    'ませんか',
    'ましょうか',
    'ましょう',
    'ました',
    'ません',
    'ますか',
    'ます',
    'でしたか',
    'でした',
    'ですか',
    'です',
    'ください',
    '下さい',
    'なさい',
    'おります',
    '参ります',
    '伺います',
    '存じます',
    '存じ上げません',
    'かしこまりました',
    '失礼いたします',
    '失礼します',
    '恐れ入ります',
    'こんにちは',
    'こんばんは',
  ];

  static const Map<String, String> _godanUtoI = {
    'う': 'い',
    'く': 'き',
    'ぐ': 'ぎ',
    'す': 'し',
    'つ': 'ち',
    'ぬ': 'に',
    'ぶ': 'び',
    'む': 'み',
    'る': 'り',
  };

  void attachTokenizer(JapaneseMorphTokenizer tokenizer) {
    _tokenizer = tokenizer;
  }

  /// Deterministically transforms Japanese text into mandatory polite form.
  /// Strictly idempotent: enforce(enforce(x, level), level) == enforce(x, level).
  String enforce(String japaneseText, PolitenessLevel level) {
    final trimmed = japaneseText.trim();
    if (trimmed.isEmpty) return '';

    final normalizedPronouns = _normalizeCasualPronouns(trimmed);
    final segments = _splitClauses(normalizedPronouns);
    final converted = segments.map((seg) => _enforceSentence(seg, level)).join();
    return converted;
  }

  String _normalizeCasualPronouns(String input) {
    return input
        .replaceAll('お前', 'あなた')
        .replaceAll('あんた', 'あなた')
        .replaceAll('てめえ', 'あなた')
        .replaceAll('俺', '私')
        .replaceAll('僕', '私');
  }

  List<String> _splitClauses(String text) {
    final matches = RegExp(r'[^。？！?!]+[。？！?!]?').allMatches(text);
    final parts = matches.map((m) => m.group(0) ?? '').where((s) => s.isNotEmpty).toList();
    return parts.isEmpty ? [text] : parts;
  }

  String _enforceSentence(String sentence, PolitenessLevel level) {
    final raw = sentence.trim();
    if (raw.isEmpty) return '';

    final trailingPunct = _extractTrailingPunctuation(raw);
    final isQuestion = trailingPunct.contains('？') || trailingPunct.contains('?');
    var core = raw.substring(0, raw.length - trailingPunct.length).trim();
    if (core.isEmpty) return raw;

    // 1. Direct lexical polite match
    final exactPolite = _politeLexicalMap[core];
    if (exactPolite != null) {
      final upgraded = _applyKeigoIfNeeded(exactPolite, level);
      return _finalizePunctuation(upgraded, trailingPunct, isQuestion);
    }

    // 2. Strip rough casual endings while remembering question nuance
    final strippedQuestion = _stripCasualQuestionParticle(core);
    final effectiveQuestion = isQuestion || strippedQuestion != null;
    if (strippedQuestion != null) {
      core = strippedQuestion;
    }
    core = _stripCasualFinalParticles(core);

    // Re-check direct lexical map after stripping casual particles (e.g., ありがとうね)
    final postStripPolite = _politeLexicalMap[core];
    if (postStripPolite != null) {
      final upgraded = _applyKeigoIfNeeded(postStripPolite, level);
      return _finalizePunctuation(upgraded, trailingPunct, effectiveQuestion);
    }

    // 3. Idempotent guard: already polite sentence
    if (_endsWithPolite(core)) {
      final upgraded = _applyKeigoIfNeeded(core, level);
      return _finalizePunctuation(upgraded, trailingPunct, effectiveQuestion);
    }

    // 4. Plain copula, negative, past, and te-form requests
    final ruleConverted = _convertPlainEnding(core, effectiveQuestion);
    final upgraded = _applyKeigoIfNeeded(ruleConverted, level);
    return _finalizePunctuation(upgraded, trailingPunct, effectiveQuestion);
  }

  String _convertPlainEnding(String core, bool isQuestion) {
    final q = isQuestion ? 'か' : '';

    if (core.endsWith('じゃなかった')) {
      return '${core.substring(0, core.length - 6)}ではありませんでした$q';
    }
    if (core.endsWith('ではなかった')) {
      return '${core.substring(0, core.length - 6)}ではありませんでした$q';
    }
    if (core.endsWith('じゃない')) {
      return '${core.substring(0, core.length - 4)}ではありません$q';
    }
    if (core.endsWith('ではない')) {
      return '${core.substring(0, core.length - 4)}ではありません$q';
    }
    if (core.endsWith('だった')) {
      return '${core.substring(0, core.length - 3)}でした$q';
    }
    if (core.endsWith('だろう') || core.endsWith('だろ')) {
      final cut = core.endsWith('だろう') ? 3 : 2;
      return '${core.substring(0, core.length - cut)}でしょうか';
    }
    if (core.endsWith('だ') && !_isPastTenseVerbDa(core)) {
      return '${core.substring(0, core.length - 1)}です$q';
    }
    if (core.endsWith('んだ') || core.endsWith('いだ')) {
      return '$coreのです$q';
    }
    if (core.endsWith('て') || core.endsWith('で')) {
      return isQuestion ? '$coreもいいですか' : '$coreください';
    }
    if (core.endsWith('かった')) {
      return '$coreです$q';
    }
    if (core.endsWith('くない')) {
      return '$coreです$q';
    }
    if (core.endsWith('たい')) {
      return '$coreです$q';
    }
    if (core.endsWith('ない')) {
      return '$coreです$q';
    }

    final verbConverted = _tryConvertPlainVerb(core, isQuestion);
    if (verbConverted != null) return verbConverted;

    // Plain past-tense verb fallback (e.g. 食べた -> 食べました / 〜たのです)
    if (core.endsWith('た')) {
      return '$coreのです$q';
    }

    // Plain i-adjective or noun phrase fallback
    return '$coreです$q';
  }

  bool _isPastTenseVerbDa(String core) {
    final tokenizer = _tokenizer;
    if (tokenizer != null) {
      final tokens = tokenizer.tokenize(core);
      if (tokens.length >= 2) {
        final last = tokens.last;
        final prev = tokens[tokens.length - 2];
        if (last.surfaceForm == 'だ' && prev.pos == '動詞') {
          return true;
        }
      }
    }
    return core.endsWith('んだ') || core.endsWith('いだ');
  }

  String? _tryConvertPlainVerb(String core, bool isQuestion) {
    final q = isQuestion ? 'か' : '';
    if (core.endsWith('する')) {
      return '${core.substring(0, core.length - 2)}します$q';
    }
    if (core.endsWith('した')) {
      return '${core.substring(0, core.length - 2)}しました$q';
    }
    if (core.endsWith('しない')) {
      return '${core.substring(0, core.length - 3)}しません$q';
    }
    if (core.endsWith('来る')) {
      return '${core.substring(0, core.length - 2)}来ます$q';
    }
    if (core.endsWith('くる')) {
      return '${core.substring(0, core.length - 2)}きます$q';
    }

    final tokenizer = _tokenizer;
    if (tokenizer != null) {
      final tokens = tokenizer.tokenize(core);
      if (tokens.isNotEmpty) {
        final last = tokens.last;
        if (last.pos == '動詞' && last.conjugatedForm == '基本形') {
          final converted = _conjugateVerbTokenToMasu(last);
          if (converted != null) {
            final cutIndex = core.length - last.surfaceForm.length;
            final prefix = core.substring(0, cutIndex);
            return '$prefix$converted$q';
          }
        }
        if (last.pos == '形容詞') {
          return '$coreです$q';
        }
      }
    }

    // Heuristic dictionary verb ending fallback when tokenizer is unavailable
    if (core.length >= 2) {
      final lastChar = core[core.length - 1];
      if (lastChar == 'る' && _looksLikeIchidan(core)) {
        return '${core.substring(0, core.length - 1)}ます$q';
      }
      final iStem = _godanUtoI[lastChar];
      if (iStem != null && lastChar != 'る') {
        return '${core.substring(0, core.length - 1)}$iStemます$q';
      }
    }
    return null;
  }

  String? _conjugateVerbTokenToMasu(JapaneseToken token) {
    final surface = token.surfaceForm;
    final cType = token.conjugatedType;
    if (surface.isEmpty) return null;
    if (cType.startsWith('一段')) {
      return '${surface.substring(0, surface.length - 1)}ます';
    }
    if (cType.startsWith('五段')) {
      final lastChar = surface[surface.length - 1];
      final stem = _godanUtoI[lastChar];
      if (stem != null) {
        return '${surface.substring(0, surface.length - 1)}$stemます';
      }
    }
    if (cType.startsWith('サ変')) {
      return '${surface.substring(0, surface.length - 2)}します';
    }
    if (cType.startsWith('カ変')) {
      return surface == '来る' ? '来ます' : 'きます';
    }
    return null;
  }

  bool _looksLikeIchidan(String text) {
    if (text.length < 2) return false;
    final prev = text[text.length - 2];
    const ieRow = 'いきしちにひみりぎじぢびぴえけせてねへめれげぜでべぺ食見寝開閉教覚考';
    return ieRow.contains(prev);
  }

  String _applyKeigoIfNeeded(String politeText, PolitenessLevel level) {
    if (level != PolitenessLevel.formalKeigo) return politeText;
    final exact = _keigoUpgrades[politeText];
    if (exact != null) return exact;

    var result = politeText;
    if (result.endsWith('てください') && !result.endsWith('いただけますでしょうか')) {
      result = '${result.substring(0, result.length - 4)}いただけますでしょうか';
    } else if (result.endsWith('でください') && !result.endsWith('いただけますでしょうか')) {
      result = '${result.substring(0, result.length - 4)}いただけますでしょうか';
    } else if (result.endsWith('ですか') && !result.endsWith('でしょうか')) {
      result = '${result.substring(0, result.length - 3)}でしょうか';
    } else if (result.endsWith('ありますか') && !result.endsWith('ございますでしょうか')) {
      result = '${result.substring(0, result.length - 4)}ございますでしょうか';
    } else if (result.endsWith('あります') && !result.endsWith('ございます')) {
      result = '${result.substring(0, result.length - 3)}ございます';
    } else if (result.endsWith('します') && !result.endsWith('いたします')) {
      result = '${result.substring(0, result.length - 3)}いたします';
    }
    return result;
  }

  bool _endsWithPolite(String core) {
    return _alreadyPoliteEndings.any(core.endsWith);
  }

  String? _stripCasualQuestionParticle(String core) {
    if (core.endsWith('の') && core.length > 2 && !core.endsWith('もの')) {
      return core.substring(0, core.length - 1);
    }
    if (core.endsWith('かな') && core.length > 2) {
      return core.substring(0, core.length - 2);
    }
    return null;
  }

  String _stripCasualFinalParticles(String core) {
    var result = core;
    const roughParticles = ['じゃん', 'ぞ', 'ぜ', 'よ', 'ね', 'さ'];
    for (final p in roughParticles) {
      if (result.endsWith(p) && result.length > p.length + 1) {
        final candidate = result.substring(0, result.length - p.length);
        if (!candidate.endsWith('ま') && !candidate.endsWith('で')) {
          result = candidate;
          break;
        }
      }
    }
    return result;
  }

  String _extractTrailingPunctuation(String text) {
    final match = RegExp(r'[。？！?!]+$').firstMatch(text);
    return match?.group(0) ?? '';
  }

  String _finalizePunctuation(String text, String originalPunct, bool isQuestion) {
    if (isQuestion) {
      final hasKa = text.endsWith('か') || text.endsWith('でしょうか');
      final base = hasKa ? text : '$textか';
      return '$base？';
    }
    if (originalPunct.isNotEmpty) {
      final normalized = originalPunct
          .replaceAll('?', '？')
          .replaceAll('!', '。');
      return '$text$normalized';
    }
    return '$text。';
  }
}
