import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kotto/domain/models/translation_models.dart';
import 'package:kotto/domain/services/bundled_lexicon_translator.dart';
import 'package:kotto/domain/services/japanese_morph_tokenizer.dart';
import 'package:kotto/domain/services/japanese_reading_engine.dart';
import 'package:kotto/domain/services/kana_romaji_converter.dart';

void main() {
  late BundledLexiconTranslator translator;

  setUpAll(() async {
    translator = BundledLexiconTranslator();
    final raw = File('assets/data/polite_lexicon.json').readAsStringSync();
    translator.loadFromJsonString(raw);
    final tokenizer = await JapaneseMorphTokenizer.build();
    final readingEngine = JapaneseReadingEngine(tokenizer: tokenizer);
    translator.indexHiraganaReadings(
      (ja) => readingEngine.analyze(ja).ttsKanaText,
    );
  });

  group('BundledLexiconTranslator', () {
    test('translates core travel phrases in Polite and Formal Keigo offline', () {
      expect(
        translator.translate(
          input: 'Excuse me, where is the station?',
          direction: TranslationDirection.enToJa,
          politenessLevel: PolitenessLevel.polite,
        ),
        'すみません、駅はどこですか？',
      );
      expect(
        translator.translate(
          input: 'Excuse me, where is the station?',
          direction: TranslationDirection.enToJa,
          politenessLevel: PolitenessLevel.formalKeigo,
        ),
        '恐れ入りますが、駅はどちらでしょうか？',
      );
    });

    test('supports slot-based compositional offline phrases', () {
      expect(
        translator.translate(
          input: 'Where is the pharmacy?',
          direction: TranslationDirection.enToJa,
          politenessLevel: PolitenessLevel.polite,
        ),
        'すみません、薬局はどこですか？',
      );
      expect(
        translator.translate(
          input: 'I would like coffee please',
          direction: TranslationDirection.enToJa,
          politenessLevel: PolitenessLevel.formalKeigo,
        ),
        'コーヒーをいただけますでしょうか？',
      );
    });

    test('supports Japanese -> English reverse offline lookup (Kanji, Hiragana, and Romaji)', () {
      expect(
        translator.translate(
          input: 'ありがとうございます。',
          direction: TranslationDirection.jaToEn,
          politenessLevel: PolitenessLevel.polite,
        ),
        'Thank you',
      );
      expect(
        translator.translate(
          input: 'arigatou gozaimasu',
          direction: TranslationDirection.jaToEn,
          politenessLevel: PolitenessLevel.polite,
        ),
        'Thank you',
      );
      expect(
        translator.translate(
          input: 'sumimasen, eki wa doko desu ka?',
          direction: TranslationDirection.jaToEn,
          politenessLevel: PolitenessLevel.polite,
        ),
        'Excuse me where is the station',
      );
      expect(
        KanaRomajiConverter.romajiToHiragana('chotto matte kudasai'),
        'ちょっとまってください',
      );
    });
  });
}
