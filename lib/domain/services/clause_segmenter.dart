/// Pure-Dart clause segmenter for both English and Japanese (punctuated or unpunctuated).
/// Prevents ML Kit's compact on-device NMT model from hitting early `<EOS>` truncation
/// on long run-on voice transcripts or multi-sentence paragraphs.
class ClauseSegmenter {
  static const int _maxEnglishWordsPerChunk = 12;
  static const int _maxJapaneseCharsPerChunk = 36;

  static final RegExp _enLeadingGreeting = RegExp(
    r'^(hello everyone|good morning everyone|good afternoon everyone|good evening everyone|hi everyone|good morning|good afternoon|good evening|hello|hi)\b[\s,]*',
    caseSensitive: false,
  );

  static final RegExp _enClauseStarter = RegExp(
    r'\s+(?=(?:my name is|i\x27m |i’m |i am |i work |i live |i study |i would like |i want |nice to meet you|pleased to meet you|thank you|excuse me|could you|can you|where is|how much)\b)',
    caseSensitive: false,
  );

  static final RegExp _jaPoliteBoundary = RegExp(
    r'(おはようございます|こんにちは|こんばんは|はじめまして|初めまして|みなさん|みんなさん|みなさま|皆様|と申します|ともうします|よろしくお願いします|よろしくお願いいたします|よろしくおねがいします|ありがとうございます|誠にありがとうございます|申し訳ございません|申し訳ありません|でしょうか|ですか|ますか|でしたか|ましたか|ませんか|ございます|ました|ません|ます|でした|です|ください)(?=[^\s。？！?!、,かのがてとしけ])',
  );

  static final RegExp _enDanglingConnector = RegExp(
    r'^(?:as|and|so|but|well|um|uh|like|now|because|that)$',
    caseSensitive: false,
  );

  /// Splits English text into safe, natural clauses even when punctuation is absent.
  static List<String> splitEnglish(
    String text, {
    required bool Function(String candidate) isKnownIdiom,
  }) {
    final primary = text
        .split(RegExp(r'[.?!;\n]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final result = <String>[];
    for (final sentence in primary) {
      final commaParts = sentence
          .split(RegExp(r',\s*'))
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toList();

      final candidates = (commaParts.length > 1 && commaParts.any(isKnownIdiom))
          ? commaParts
          : [sentence];

      for (final candidate in candidates) {
        result.addAll(_splitUnpunctuatedEnglish(candidate));
      }
    }
    return result;
  }

  static List<String> _splitUnpunctuatedEnglish(String text) {
    final chunks = <String>[];
    var remaining = text.trim();
    if (remaining.isEmpty) return chunks;

    // 1. Separate leading greeting when followed by more speech
    final greetMatch = _enLeadingGreeting.firstMatch(remaining);
    if (greetMatch != null && greetMatch.end < remaining.length) {
      final greeting = greetMatch.group(1)!.trim();
      final rest = remaining.substring(greetMatch.end).trim();
      if (rest.isNotEmpty) {
        chunks.add(greeting);
        remaining = rest;
      }
    }

    // 2. Split before natural clause starters (my name is, I'm, Nice to meet you, etc.)
    final starterParts = remaining
        .split(_enClauseStarter)
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty && !_enDanglingConnector.hasMatch(s))
        .toList();

    // 3. Enforce max word budget per chunk so ML Kit never truncates long clauses
    for (final part in starterParts) {
      chunks.addAll(_capEnglishChunkLength(part));
    }

    return chunks;
  }

  static List<String> _capEnglishChunkLength(String clause) {
    final words = clause.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    // Avoid leaving a tiny 1-3 word trailing orphan like "Tokyo" -> "東京です。".
    if (words.length <= _maxEnglishWordsPerChunk + 3) return [clause];

    final out = <String>[];
    var start = 0;
    while (start < words.length) {
      if (words.length - start <= _maxEnglishWordsPerChunk + 3) {
        out.add(words.sublist(start).join(' '));
        break;
      }

      // Prefer splitting cleanly at a conjunction near the target window
      var splitAt = start + _maxEnglishWordsPerChunk;
      for (var i = start + 6; i <= start + _maxEnglishWordsPerChunk && i < words.length; i++) {
        final w = words[i].toLowerCase();
        if (w == 'and' || w == 'but' || w == 'so' || w == 'because' || w == 'then') {
          splitAt = i;
          break;
        }
      }
      out.add(words.sublist(start, splitAt).join(' '));
      start = splitAt;
    }
    return out;
  }

  /// Splits Japanese text into safe, natural clauses even when `。` is omitted.
  static List<String> splitJapanese(
    String text, {
    required bool Function(String candidate) resolvesDirectly,
    required bool Function(String candidate) isKnownClause,
  }) {
    final primary = text
        .split(RegExp(r'[。？！?!\n]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final result = <String>[];
    for (final sentence in primary) {
      if (resolvesDirectly(sentence)) {
        result.add(sentence);
        continue;
      }

      // Insert virtual breaks after polite/finite endings inside run-on Japanese speech
      final withBreaks = sentence.replaceAllMapped(
        _jaPoliteBoundary,
        (m) => '${m.group(1)}\n',
      );
      final subSentences = withBreaks
          .split('\n')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();

      for (final sub in subSentences) {
        if (resolvesDirectly(sub)) {
          result.add(sub);
          continue;
        }
        final commaParts = sub
            .split(RegExp(r'[、,]+'))
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList();
        if (commaParts.length > 1 && commaParts.any(isKnownClause)) {
          for (final cp in commaParts) {
            result.addAll(_capJapaneseChunkLength(cp));
          }
        } else {
          result.addAll(_capJapaneseChunkLength(sub));
        }
      }
    }
    return result;
  }

  static List<String> _capJapaneseChunkLength(String clause) {
    if (clause.length <= _maxJapaneseCharsPerChunk) return [clause];

    final out = <String>[];
    var remaining = clause;
    while (remaining.length > _maxJapaneseCharsPerChunk) {
      var cut = _maxJapaneseCharsPerChunk;
      // Prefer splitting after a Japanese particle or comma within [20, 36]
      for (var i = _maxJapaneseCharsPerChunk; i >= 20; i--) {
        final ch = remaining[i - 1];
        if (ch == '、' || ch == 'が' || ch == 'で' || ch == 'に' || ch == 'を' || ch == 'は') {
          cut = i;
          break;
        }
      }
      out.add(remaining.substring(0, cut).trim());
      remaining = remaining.substring(cut).trim();
    }
    if (remaining.isNotEmpty) {
      out.add(remaining);
    }
    return out;
  }
}
