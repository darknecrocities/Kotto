import '../models/translation_models.dart';
import 'japanese_morph_tokenizer.dart';
import 'kana_romaji_converter.dart';

/// Pure-Dart offline Kanji -> word-spaced Hiragana & Hepburn Romaji engine.
class JapaneseReadingEngine {
  JapaneseReadingEngine({JapaneseMorphTokenizer? tokenizer})
      : _tokenizer = tokenizer;

  JapaneseMorphTokenizer? _tokenizer;

  bool get isReady => _tokenizer != null;

  void attachTokenizer(JapaneseMorphTokenizer tokenizer) {
    _tokenizer = tokenizer;
  }

  Future<void> initialize() async {
    if (_tokenizer != null) return;
    _tokenizer = await JapaneseMorphTokenizer.build();
  }

  /// Converts Japanese text into prominent read-aloud Romaji, word-spaced Hiragana,
  /// standard Kanji reference, and clean Kana for Kokoro TTS phonemization.
  JapaneseReading analyze(String japaneseText) {
    final cleaned = japaneseText.trim();
    if (cleaned.isEmpty) {
      return const JapaneseReading(
        kanjiText: '',
        hiraganaText: '',
        romajiText: '',
        ttsKanaText: '',
      );
    }

    final tokenizer = _tokenizer;
    if (tokenizer == null) {
      return _fallbackAnalyze(cleaned);
    }

    final tokens = tokenizer.tokenize(cleaned);
    final hiraParts = <String>[];
    final romajiParts = <String>[];
    final ttsParts = <String>[];

    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      final surface = token.surfaceForm;
      final pos = token.pos;
      final isPunctuation = pos == '記号' || _isPunctuation(surface);
      final isAttachable = _shouldAttachToPrevious(token, i > 0 ? tokens[i - 1] : null);

      final readingHira = _resolveTokenHiragana(token);
      final readingRomaji = _resolveTokenRomaji(token, readingHira);

      if (isPunctuation) {
        _appendAttached(hiraParts, surface);
        _appendAttached(romajiParts, readingRomaji);
        ttsParts.add(surface);
      } else if (isAttachable && hiraParts.isNotEmpty) {
        _appendAttached(hiraParts, readingHira);
        _appendAttached(romajiParts, readingRomaji);
        ttsParts.add(readingHira);
      } else {
        hiraParts.add(readingHira);
        romajiParts.add(readingRomaji);
        ttsParts.add(readingHira);
      }
    }

    final hiraganaText = hiraParts
        .join(' ')
        .replaceAll(RegExp(r'\s+([、。？！])'), r'$1')
        .trim();
    final romajiText = KanaRomajiConverter.formatSentenceRomaji(
      romajiParts.join(' '),
    );
    final ttsKanaText = ttsParts.join();

    return JapaneseReading(
      kanjiText: cleaned,
      hiraganaText: hiraganaText,
      romajiText: romajiText,
      ttsKanaText: ttsKanaText,
    );
  }

  String _resolveTokenHiragana(JapaneseToken token) {
    final surface = token.surfaceForm;
    if (token.pos == '助詞' && (surface == 'は' || surface == 'へ' || surface == 'を')) {
      return surface;
    }
    final rawReading = token.reading;
    if (rawReading == null || rawReading.isEmpty || rawReading == '*') {
      return KanaRomajiConverter.katakanaToHiragana(surface);
    }
    return KanaRomajiConverter.katakanaToHiragana(rawReading);
  }

  String _resolveTokenRomaji(JapaneseToken token, String hiragana) {
    final surface = token.surfaceForm;
    if (surface == 'こんにちは') return 'konnichiwa';
    if (surface == 'こんばんは') return 'konbanwa';
    if (token.pos == '助詞') {
      if (surface == 'は') return 'wa';
      if (surface == 'へ') return 'e';
      if (surface == 'を') return 'o';
    }
    final pronunciation = token.pronunciation;
    if (pronunciation != null &&
        pronunciation.isNotEmpty &&
        pronunciation != '*') {
      final pronHira = KanaRomajiConverter.katakanaToHiragana(pronunciation);
      if (surface == 'は' && pronHira == 'わ') return 'wa';
      if (surface == 'へ' && pronHira == 'え') return 'e';
    }
    return KanaRomajiConverter.hiraganaToRomaji(hiragana);
  }

  bool _shouldAttachToPrevious(JapaneseToken current, JapaneseToken? previous) {
    if (previous == null) return false;
    final pos = current.pos;
    final posDetail = current.posDetail1;
    final surface = current.surfaceForm;
    // Keep copula です/でした/でしょ spaced for clearer read-aloud rhythm (e.g. "doko desu ka?").
    if (surface == 'です' || surface == 'でした' || surface == 'でしょ') {
      return false;
    }
    if (pos == '助動詞') return true;
    if (posDetail == '接尾' || posDetail == '非自立') return true;
    if (pos == '助詞' && (posDetail == '接続助詞' || posDetail == '終助詞')) {
      return surface == 'て' || surface == 'で';
    }
    if (previous.pos == '接頭詞') return true;
    if (previous.pos == '動詞' && pos == '動詞' && posDetail == '非自立') {
      return true;
    }
    return false;
  }

  void _appendAttached(List<String> parts, String value) {
    if (parts.isEmpty) {
      parts.add(value);
      return;
    }
    parts[parts.length - 1] = '${parts.last}$value';
  }

  bool _isPunctuation(String s) {
    return RegExp(r'^[、。？！,.?!「」『』（）()\s]+$').hasMatch(s);
  }

  JapaneseReading _fallbackAnalyze(String text) {
    final hira = KanaRomajiConverter.katakanaToHiragana(text);
    final romaji = KanaRomajiConverter.formatSentenceRomaji(
      KanaRomajiConverter.hiraganaToRomaji(hira),
    );
    return JapaneseReading(
      kanjiText: text,
      hiraganaText: hira,
      romajiText: romaji,
      ttsKanaText: hira,
    );
  }
}
