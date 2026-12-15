import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kotto/domain/models/translation_models.dart';
import 'package:kotto/domain/services/bundled_lexicon_translator.dart';

void main() {
  late BundledLexiconTranslator translator;

  setUpAll(() {
    translator = BundledLexiconTranslator();
    final raw = File('assets/data/polite_lexicon.json').readAsStringSync();
    translator.loadFromJsonString(raw);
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

    test('supports Japanese -> English reverse offline lookup', () {
      expect(
        translator.translate(
          input: 'ありがとうございます。',
          direction: TranslationDirection.jaToEn,
          politenessLevel: PolitenessLevel.polite,
        ),
        'Thank you',
      );
    });
  });
}
