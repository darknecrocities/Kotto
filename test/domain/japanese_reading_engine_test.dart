import 'package:flutter_test/flutter_test.dart';
import 'package:kotto/domain/services/japanese_morph_tokenizer.dart';
import 'package:kotto/domain/services/japanese_reading_engine.dart';

void main() {
  late JapaneseReadingEngine readingEngine;

  setUpAll(() async {
    final tokenizer = await JapaneseMorphTokenizer.build();
    readingEngine = JapaneseReadingEngine(tokenizer: tokenizer);
  });

  group('JapaneseReadingEngine', () {
    test('converts Kanji sentence into word-spaced Hiragana and particle-aware Romaji', () {
      final reading = readingEngine.analyze('すみません、駅はどこですか？');

      expect(reading.kanjiText, 'すみません、駅はどこですか？');
      expect(reading.hiraganaText, contains('えき'));
      expect(reading.hiraganaText, contains('は'));
      expect(reading.hiraganaText, contains('どこ'));
      expect(reading.hiraganaText, isNot(contains('駅')));
      expect(reading.romajiText.toLowerCase(), contains('sumimasen'));
      expect(reading.romajiText.toLowerCase(), contains('eki wa doko desu ka?'));
      expect(reading.ttsKanaText, isNot(contains('駅')));
    });

    test('handles particle を -> o and へ -> e cleanly', () {
      final reading = readingEngine.analyze('お会計をお願いします。');
      expect(reading.hiraganaText, isNot(contains('会')));
      expect(reading.hiraganaText, isNot(contains('願')));
      expect(reading.romajiText.toLowerCase(), contains('o '));
      expect(reading.romajiText.toLowerCase(), contains('onegai'));

      final toTokyo = readingEngine.analyze('東京へ行きます。');
      expect(toTokyo.romajiText.toLowerCase(), contains('tōkyō e'));
      expect(toTokyo.romajiText.toLowerCase(), contains('ikimasu'));
    });

    test('handles empty input safely', () {
      final reading = readingEngine.analyze('   ');
      expect(reading.kanjiText, isEmpty);
      expect(reading.hiraganaText, isEmpty);
      expect(reading.romajiText, isEmpty);
      expect(reading.ttsKanaText, isEmpty);
    });
  });
}
