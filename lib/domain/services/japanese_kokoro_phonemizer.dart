import 'kana_romaji_converter.dart';

/// Pure-Dart Japanese Kana -> Kokoro IPA phoneme converter for sherpa_onnx >= 2.0.
/// Every emitted Unicode codepoint maps strictly to Kokoro's `tokens.txt` IPA inventory.
class JapaneseKokoroPhonemizer {
  static const Map<String, String> _digraphs = {
    'きゃ': 'kʲa', 'きゅ': 'kʲɯ', 'きょ': 'kʲo',
    'しゃ': 'ɕa', 'しゅ': 'ɕɯ', 'しょ': 'ɕo',
    'ちゃ': 'ʨa', 'ちゅ': 'ʨɯ', 'ちょ': 'ʨo',
    'にゃ': 'ɲa', 'にゅ': 'ɲɯ', 'にょ': 'ɲo',
    'ひゃ': 'ça', 'ひゅ': 'çɯ', 'ひょ': 'ço',
    'みゃ': 'mʲa', 'みゅ': 'mʲɯ', 'みょ': 'mʲo',
    'りゃ': 'ɾʲa', 'りゅ': 'ɾʲɯ', 'りょ': 'ɾʲo',
    'ぎゃ': 'ɡʲa', 'ぎゅ': 'ɡʲɯ', 'ぎょ': 'ɡʲo',
    'じゃ': 'ʥa', 'じゅ': 'ʥɯ', 'じょ': 'ʥo',
    'ぢゃ': 'ʥa', 'ぢゅ': 'ʥɯ', 'ぢょ': 'ʥo',
    'びゃ': 'bʲa', 'びゅ': 'bʲɯ', 'びょ': 'bʲo',
    'ぴゃ': 'pʲa', 'ぴゅ': 'pʲɯ', 'ぴょ': 'pʲo',
    'ふぁ': 'ɸa', 'ふぃ': 'ɸi', 'ふぇ': 'ɸe', 'ふぉ': 'ɸo',
    'てぃ': 'ti', 'でぃ': 'di', 'とぅ': 'tɯ', 'どぅ': 'dɯ',
    'しぇ': 'ɕe', 'ちぇ': 'ʨe', 'じぇ': 'ʥe',
    'うぃ': 'wi', 'うぇ': 'we', 'うぉ': 'wo',
  };

  static const Map<String, String> _monographs = {
    'あ': 'a', 'い': 'i', 'う': 'ɯ', 'え': 'e', 'お': 'o',
    'か': 'ka', 'き': 'ki', 'く': 'kɯ', 'け': 'ke', 'こ': 'ko',
    'さ': 'sa', 'し': 'ɕi', 'す': 'sɯ', 'せ': 'se', 'そ': 'so',
    'た': 'ta', 'ち': 'ʨi', 'つ': 'ʦɯ', 'て': 'te', 'と': 'to',
    'な': 'na', 'に': 'ɲi', 'ぬ': 'nɯ', 'ね': 'ne', 'の': 'no',
    'は': 'ha', 'ひ': 'çi', 'ふ': 'ɸɯ', 'へ': 'he', 'ほ': 'ho',
    'ま': 'ma', 'み': 'mi', 'む': 'mɯ', 'め': 'me', 'も': 'mo',
    'や': 'ja', 'ゆ': 'jɯ', 'よ': 'jo',
    'ら': 'ɾa', 'り': 'ɾi', 'る': 'ɾɯ', 'れ': 'ɾe', 'ろ': 'ɾo',
    'わ': 'wa', 'ゐ': 'i', 'ゑ': 'e', 'を': 'o', 'ん': 'ɴ',
    'が': 'ɡa', 'ぎ': 'ɡi', 'ぐ': 'ɡɯ', 'げ': 'ɡe', 'ご': 'ɡo',
    'ざ': 'za', 'じ': 'ʥi', 'ず': 'zɯ', 'ぜ': 'ze', 'ぞ': 'zo',
    'だ': 'da', 'ぢ': 'ʥi', 'づ': 'zɯ', 'で': 'de', 'ど': 'do',
    'ば': 'ba', 'び': 'bi', 'ぶ': 'bɯ', 'べ': 'be', 'ぼ': 'bo',
    'ぱ': 'pa', 'ぴ': 'pi', 'ぷ': 'pɯ', 'ぺ': 'pe', 'ぽ': 'po',
    'ぁ': 'a', 'ぃ': 'i', 'ぅ': 'ɯ', 'ぇ': 'e', 'ぉ': 'o',
    'ゃ': 'ja', 'ゅ': 'jɯ', 'ょ': 'jo', 'ゔ': 'bɯ',
    '、': ', ', '。': '. ', '？': '? ', '！': '! ',
    ',': ', ', '.': '. ', '?': '? ', '!': '! ',
    '　': ' ', ' ': ' ',
  };

  /// Converts word-spaced Hiragana (preserving Kuromoji particle spaces)
  /// into Kokoro IPA string ready for `OfflineTtsGenerationConfig.phonemeCodepoints`.
  static String toKokoroIpa(String spacedHiragana) {
    final normalized = KanaRomajiConverter.katakanaToHiragana(spacedHiragana)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (normalized.isEmpty) return '';

    final words = normalized.split(' ');
    final ipaWords = <String>[];

    for (final rawWord in words) {
      if (rawWord.isEmpty) continue;
      // Standalone grammatical particles は -> wa, へ -> e, を -> o
      if (rawWord == 'は') {
        ipaWords.add('wa');
        continue;
      }
      if (rawWord == 'へ') {
        ipaWords.add('e');
        continue;
      }
      if (rawWord == 'を') {
        ipaWords.add('o');
        continue;
      }
      final ipa = _convertWord(rawWord);
      if (ipa.isNotEmpty) {
        ipaWords.add(ipa);
      }
    }

    return ipaWords
        .join(' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'\s+([,.?!])'), r'$1')
        .trim();
  }

  static List<int> toCodepoints(String spacedHiragana) {
    final ipa = toKokoroIpa(spacedHiragana);
    return ipa.runes.toList();
  }

  static String _convertWord(String word) {
    final out = StringBuffer();
    var i = 0;

    while (i < word.length) {
      final ch = word[i];

      if (ch == 'っ') {
        out.write('ʔ');
        i += 1;
        continue;
      }

      if (ch == 'ー') {
        out.write('ː');
        i += 1;
        continue;
      }

      if (i + 1 < word.length) {
        final pair = word.substring(i, i + 2);
        final mappedPair = _digraphs[pair];
        if (mappedPair != null) {
          out.write(mappedPair);
          i += 2;
          continue;
        }
      }

      final mapped = _monographs[ch];
      if (mapped != null) {
        out.write(mapped);
      }
      i += 1;
    }

    // Natural Japanese long vowels (o+ɯ -> oː, e+i -> eː, ɯ+ɯ -> ɯː)
    return out
        .toString()
        .replaceAll('oɯ', 'oː')
        .replaceAll('oo', 'oː')
        .replaceAll('ɯɯ', 'ɯː');
  }
}
