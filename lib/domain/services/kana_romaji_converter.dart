/// Pure-Dart Kana and Modified Hepburn Romaji converter optimized for read-aloud clarity.
class KanaRomajiConverter {
  static const Map<String, String> _digraphs = {
    'きゃ': 'kya', 'きゅ': 'kyu', 'きょ': 'kyo',
    'しゃ': 'sha', 'しゅ': 'shu', 'しょ': 'sho',
    'ちゃ': 'cha', 'ちゅ': 'chu', 'ちょ': 'cho',
    'にゃ': 'nya', 'にゅ': 'nyu', 'にょ': 'nyo',
    'ひゃ': 'hya', 'ひゅ': 'hyu', 'ひょ': 'hyo',
    'みゃ': 'mya', 'みゅ': 'myu', 'みょ': 'myo',
    'りゃ': 'rya', 'りゅ': 'ryu', 'りょ': 'ryo',
    'ぎゃ': 'gya', 'ぎゅ': 'gyu', 'ぎょ': 'gyo',
    'じゃ': 'ja', 'じゅ': 'ju', 'じょ': 'jo',
    'ぢゃ': 'ja', 'ぢゅ': 'ju', 'ぢょ': 'jo',
    'びゃ': 'bya', 'びゅ': 'byu', 'びょ': 'byo',
    'ぴゃ': 'pya', 'ぴゅ': 'pyu', 'ぴょ': 'pyo',
    'ふぁ': 'fa', 'ふぃ': 'fi', 'ふぇ': 'fe', 'ふぉ': 'fo',
    'てぃ': 'ti', 'でぃ': 'di', 'とぅ': 'tu', 'どぅ': 'du',
    'うぃ': 'wi', 'うぇ': 'we', 'うぉ': 'wo',
    'しぇ': 'she', 'ちぇ': 'che', 'じぇ': 'je',
    'ゔぁ': 'va', 'ゔぃ': 'vi', 'ゔぇ': 've', 'ゔぉ': 'vo',
  };

  static const Map<String, String> _monographs = {
    'あ': 'a', 'い': 'i', 'う': 'u', 'え': 'e', 'お': 'o',
    'か': 'ka', 'き': 'ki', 'く': 'ku', 'け': 'ke', 'こ': 'ko',
    'さ': 'sa', 'し': 'shi', 'す': 'su', 'せ': 'se', 'そ': 'so',
    'た': 'ta', 'ち': 'chi', 'つ': 'tsu', 'て': 'te', 'と': 'to',
    'な': 'na', 'に': 'ni', 'ぬ': 'nu', 'ね': 'ne', 'の': 'no',
    'は': 'ha', 'ひ': 'hi', 'ふ': 'fu', 'へ': 'he', 'ほ': 'ho',
    'ま': 'ma', 'み': 'mi', 'む': 'mu', 'め': 'me', 'も': 'mo',
    'や': 'ya', 'ゆ': 'yu', 'よ': 'yo',
    'ら': 'ra', 'り': 'ri', 'る': 'ru', 'れ': 're', 'ろ': 'ro',
    'わ': 'wa', 'ゐ': 'i', 'ゑ': 'e', 'を': 'o', 'ん': 'n',
    'が': 'ga', 'ぎ': 'gi', 'ぐ': 'gu', 'げ': 'ge', 'ご': 'go',
    'ざ': 'za', 'じ': 'ji', 'ず': 'zu', 'ぜ': 'ze', 'ぞ': 'zo',
    'だ': 'da', 'ぢ': 'ji', 'づ': 'zu', 'で': 'de', 'ど': 'do',
    'ば': 'ba', 'び': 'bi', 'ぶ': 'bu', 'べ': 'be', 'ぼ': 'bo',
    'ぱ': 'pa', 'ぴ': 'pi', 'ぷ': 'pu', 'ぺ': 'pe', 'ぽ': 'po',
    'ぁ': 'a', 'ぃ': 'i', 'ぅ': 'u', 'ぇ': 'e', 'ぉ': 'o',
    'ゃ': 'ya', 'ゅ': 'yu', 'ょ': 'yo', 'ゔ': 'vu',
    '、': ',', '。': '.', '？': '?', '！': '!', '・': ' ', '　': ' ',
  };

  static const Map<String, String> _macrons = {
    'a': 'ā',
    'i': 'ī',
    'u': 'ū',
    'e': 'ē',
    'o': 'ō',
  };

  static String katakanaToHiragana(String input) {
    final buffer = StringBuffer();
    for (final code in input.runes) {
      if (code >= 0x30A1 && code <= 0x30F6) {
        buffer.writeCharCode(code - 0x60);
      } else {
        buffer.writeCharCode(code);
      }
    }
    return buffer.toString();
  }

  static String hiraganaToRomaji(String input) {
    final hira = katakanaToHiragana(input);
    final out = StringBuffer();
    var i = 0;

    while (i < hira.length) {
      final current = hira[i];

      if (current == 'っ') {
        final next = _peekRomaji(hira, i + 1);
        if (next != null && next.isNotEmpty) {
          out.write(next.startsWith('ch') ? 't' : next[0]);
        }
        i += 1;
        continue;
      }

      if (current == 'ー') {
        _applyLongVowel(out);
        i += 1;
        continue;
      }

      if (i + 1 < hira.length) {
        final pair = hira.substring(i, i + 2);
        final mappedPair = _digraphs[pair];
        if (mappedPair != null) {
          out.write(mappedPair);
          i += 2;
          continue;
        }
      }

      if (current == 'ん') {
        final next = _peekRomaji(hira, i + 1);
        final needsApostrophe =
            next != null && RegExp(r'^[aiueoy]').hasMatch(next);
        out.write(needsApostrophe ? "n'" : 'n');
        i += 1;
        continue;
      }

      out.write(_monographs[current] ?? current);
      i += 1;
    }

    return _applyCommonLongVowels(out.toString());
  }

  static String? _peekRomaji(String hira, int index) {
    if (index >= hira.length) return null;
    if (index + 1 < hira.length) {
      final pair = _digraphs[hira.substring(index, index + 2)];
      if (pair != null) return pair;
    }
    return _monographs[hira[index]];
  }

  static void _applyLongVowel(StringBuffer out) {
    final current = out.toString();
    if (current.isEmpty) return;
    final last = current[current.length - 1];
    final lengthened = _macrons[last];
    if (lengthened == null) return;
    final prefix = current.substring(0, current.length - 1);
    out
      ..clear()
      ..write(prefix)
      ..write(lengthened);
  }

  static String _applyCommonLongVowels(String raw) {
    return raw
        .replaceAll('ou', 'ō')
        .replaceAll('oo', 'ō')
        .replaceAll('uu', 'ū');
  }

  static const Map<String, String> _romajiToHiraMap = {
    // 3-char Hepburn & Kunrei sequences
    'kya': 'きゃ', 'kyu': 'きゅ', 'kyo': 'きょ',
    'sha': 'しゃ', 'shu': 'しゅ', 'sho': 'しょ', 'shi': 'し',
    'cha': 'ちゃ', 'chu': 'ちゅ', 'cho': 'ちょ', 'chi': 'ち',
    'tsu': 'つ', 'nya': 'にゃ', 'nyu': 'にゅ', 'nyo': 'にょ',
    'hya': 'ひゃ', 'hyu': 'ひゅ', 'hyo': 'ひょ',
    'mya': 'みゃ', 'myu': 'みゅ', 'myo': 'みょ',
    'rya': 'りゃ', 'ryu': 'りゅ', 'ryo': 'りょ',
    'gya': 'ぎゃ', 'gyu': 'ぎゅ', 'gyo': 'ぎょ',
    'bya': 'びゃ', 'byu': 'びゅ', 'byo': 'びょ',
    'pya': 'ぴゃ', 'pyu': 'ぴゅ', 'pyo': 'ぴょ',
    'jya': 'じゃ', 'jyu': 'じゅ', 'jyo': 'じょ',
    'sya': 'しゃ', 'syu': 'しゅ', 'syo': 'しょ',
    'tya': 'ちゃ', 'tyu': 'ちゅ', 'tyo': 'ちょ',
    'she': 'しぇ', 'che': 'ちぇ',
    // 2-char sequences
    'ja': 'じゃ', 'ju': 'じゅ', 'jo': 'じょ', 'ji': 'じ', 'je': 'じぇ',
    'ka': 'か', 'ki': 'き', 'ku': 'く', 'ke': 'け', 'ko': 'こ',
    'sa': 'さ', 'si': 'し', 'su': 'す', 'se': 'せ', 'so': 'そ',
    'ta': 'た', 'ti': 'ち', 'tu': 'つ', 'te': 'て', 'to': 'と',
    'na': 'な', 'ni': 'に', 'nu': 'ぬ', 'ne': 'ね', 'no': 'の',
    'ha': 'は', 'hi': 'ひ', 'fu': 'ふ', 'hu': 'ふ', 'he': 'へ', 'ho': 'ほ',
    'ma': 'ま', 'mi': 'み', 'mu': 'む', 'me': 'め', 'mo': 'も',
    'ya': 'や', 'yu': 'ゆ', 'yo': 'よ',
    'ra': 'ら', 'ri': 'り', 'ru': 'る', 're': 'れ', 'ro': 'ろ',
    'wa': 'わ', 'wo': 'を',
    'ga': 'が', 'gi': 'ぎ', 'gu': 'ぐ', 'ge': 'げ', 'go': 'ご',
    'za': 'ざ', 'zi': 'じ', 'zu': 'ず', 'ze': 'ぜ', 'zo': 'ぞ',
    'da': 'だ', 'di': 'ぢ', 'du': 'づ', 'de': 'で', 'do': 'ど',
    'ba': 'ば', 'bi': 'び', 'bu': 'ぶ', 'be': 'べ', 'bo': 'ぼ',
    'pa': 'ぱ', 'pi': 'ぴ', 'pu': 'ぷ', 'pe': 'ぺ', 'po': 'ぽ',
    'fa': 'ふぁ', 'fi': 'ふぃ', 'fe': 'ふぇ', 'fo': 'ふぉ',
    'wi': 'うぃ', 'we': 'うぇ',
    // 1-char vowels & punctuation
    'a': 'あ', 'i': 'い', 'u': 'う', 'e': 'え', 'o': 'お',
    ',': '、', '.': '。', '?': '？', '!': '！',
  };

  /// Converts Hepburn/Kunrei Romaji into Hiragana purely offline.
  /// Handles macrons (ō -> おう), sokuon (chotto -> ちょっと), particles (wa -> は),
  /// and syllabic n (konnichiwa / kon'nichiwa -> こんにちは).
  static String romajiToHiragana(String input) {
    final normalized = input
        .toLowerCase()
        .replaceAll('ā', 'aa')
        .replaceAll('ī', 'ii')
        .replaceAll('ū', 'uu')
        .replaceAll('ē', 'ee')
        .replaceAll('ō', 'ou')
        .trim();
    if (normalized.isEmpty) return '';

    final words = normalized.split(RegExp(r'\s+'));
    final convertedWords = <String>[];

    for (final word in words) {
      if (word == 'wa') {
        convertedWords.add('は');
        continue;
      }
      if (word == 'e') {
        convertedWords.add('へ');
        continue;
      }
      if (word == 'o' || word == 'wo') {
        convertedWords.add('を');
        continue;
      }
      final greetingMatch =
          RegExp(r'^(konnichiwa|konbanwa)([,.?!]*)$').firstMatch(word);
      if (greetingMatch != null) {
        final stem = greetingMatch.group(1) == 'konnichiwa' ? 'こんにちは' : 'こんばんは';
        final punct = _convertRomajiWord(greetingMatch.group(2)!);
        convertedWords.add('$stem$punct');
        continue;
      }
      convertedWords.add(_convertRomajiWord(word));
    }

    return convertedWords.join();
  }

  static String _convertRomajiWord(String word) {
    final out = StringBuffer();
    var i = 0;

    while (i < word.length) {
      final ch = word[i];

      if (ch == "'" || ch == '’' || ch == '-') {
        i += 1;
        continue;
      }

      // Sokuon geminate consonants (e.g. chotto, kippu, match -> っ)
      if (i + 1 < word.length) {
        final next = word[i + 1];
        if (ch == 't' && i + 2 < word.length && word.substring(i + 1, i + 3) == 'ch') {
          out.write('っ');
          i += 1;
          continue;
        }
        if (ch == next && RegExp(r'^[bcdfghjklmpqrstvwxyz]$').hasMatch(ch)) {
          out.write('っ');
          i += 1;
          continue;
        }
      }

      // Syllabic n
      if (ch == 'n') {
        if (i + 1 >= word.length) {
          out.write('ん');
          i += 1;
          continue;
        }
        final next = word[i + 1];
        if (next == "'" || next == '’') {
          out.write('ん');
          i += 2;
          continue;
        }
        if (next == 'n') {
          out.write('ん');
          i += 1;
          continue;
        }
        if (!RegExp(r'^[aiueoy]$').hasMatch(next)) {
          out.write('ん');
          i += 1;
          continue;
        }
      }

      // Try 3-char, then 2-char, then 1-char match
      var matched = false;
      for (final len in [3, 2, 1]) {
        if (i + len <= word.length) {
          final slice = word.substring(i, i + len);
          final hira = _romajiToHiraMap[slice];
          if (hira != null) {
            out.write(hira);
            i += len;
            matched = true;
            break;
          }
        }
      }

      if (!matched) {
        out.write(ch);
        i += 1;
      }
    }

    return out.toString();
  }

  static String formatSentenceRomaji(String raw) {
    final collapsed = raw
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'\s+([,.?!])'), r'$1')
        .trim();
    if (collapsed.isEmpty) return collapsed;
    final withHead = collapsed[0].toUpperCase() + collapsed.substring(1);
    return withHead.replaceAllMapped(
      RegExp(r'([.?!]\s+)([a-z])'),
      (m) => '${m.group(1)}${m.group(2)!.toUpperCase()}',
    );
  }
}
