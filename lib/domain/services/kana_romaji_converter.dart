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

  static String formatSentenceRomaji(String raw) {
    final collapsed = raw
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'\s+([,.?!])'), r'$1')
        .trim();
    if (collapsed.isEmpty) return collapsed;
    return collapsed[0].toUpperCase() + collapsed.substring(1);
  }
}
