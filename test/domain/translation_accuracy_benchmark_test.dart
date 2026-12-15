import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kotto/domain/models/translation_models.dart';
import 'package:kotto/domain/services/bilingual_clause_pipeline.dart';
import 'package:kotto/domain/services/bundled_lexicon_translator.dart';
import 'package:kotto/domain/services/japanese_morph_tokenizer.dart';
import 'package:kotto/domain/services/japanese_politeness_engine.dart';
import 'package:kotto/domain/services/japanese_reading_engine.dart';

void main() {
  late BilingualClausePipeline pipeline;
  late JapaneseReadingEngine readingEngine;

  Future<String?> noCloudFallback(String clause, TranslationDirection dir) async =>
      null;

  setUpAll(() async {
    final tokenizer = await JapaneseMorphTokenizer.build();
    final lexicon = BundledLexiconTranslator()
      ..loadFromJsonString(
        File('assets/data/polite_lexicon.json').readAsStringSync(),
      );
    readingEngine = JapaneseReadingEngine(tokenizer: tokenizer);
    lexicon.indexHiraganaReadings(
      (ja) => readingEngine.analyze(ja).ttsKanaText,
    );
    pipeline = BilingualClausePipeline(
      lexicon: lexicon,
      politenessEngine: JapanesePolitenessEngine(tokenizer: tokenizer),
    );
  });

  group('Bilingual Translation Accuracy Benchmark (JP -> EN)', () {
    test('fixes exact screenshot multi-sentence Japanese self-introduction accurately', () async {
      final res = await pipeline.translateJaToEn(
        input: 'おはようございます。みんなさん。私はアライスさん、よろしくお願いします。',
        fallbackTranslator: noCloudFallback,
      );
      expect(res.output, 'Good morning, everyone. I am Araisu. Nice to meet you.');
      expect(res.output, isNot(contains("Everyone's")));
      expect(res.output, isNot(contains('Mr.')));
      expect(res.output.toLowerCase(), isNot(contains('thank you')));
    });

    test('accurately translates Japanese social idioms, greetings, and introductions', () async {
      const cases = <(String, String)>[
        ('おはようございます。みなさん。', 'Good morning, everyone.'),
        ('こんにちは。はじめまして。よろしくお願いします。', 'Hello. Nice to meet you.'),
        ('私はタロウです。よろしくお願いします。', 'I am Tarō. Nice to meet you.'),
        ('アロンと申します。よろしくお願いいたします。', 'I am Aron. Nice to meet you.'),
        ('お疲れ様です。', 'Thank you for your hard work.'),
        ('いただきます。', 'Thank you for the meal.'),
        ('ごちそうさまでした。', 'Thank you for the delicious meal.'),
        ('申し訳ございません。', 'I am very sorry.'),
        ('恐れ入ります。', 'Excuse me.'),
        ('すみません、駅はどこですか？', 'Excuse me where is the station.'),
        ('お会計をお願いします。', 'Check please.'),
        ('ありがとうございます。', 'Thank you very much.'),
        ('どういたしまして。', 'You are welcome.'),
        ('かしこまりました。', 'Certainly.'),
        ('お元気ですか？', 'How are you?'),
        ('またお会いしましょう。', 'See you again.'),
        ('お気をつけください。', 'Please take care.'),
        ('わかりました。', 'I understand.'),
        ('わかりません。', 'I do not understand.'),
        ('大丈夫です。', 'It is okay.'),
      ];

      for (final (ja, expected) in cases) {
        final res = await pipeline.translateJaToEn(
          input: ja,
          fallbackTranslator: noCloudFallback,
        );
        expect(res.output, expected, reason: 'JP -> EN mismatch for "$ja"');
      }
    });

    test('accurately translates Romaji Japanese -> English multi-clause sentences', () async {
      const romajiCases = <(String, String)>[
        (
          'ohayou gozaimasu. minasan. yoroshiku onegaishimasu.',
          'Good morning, everyone. Nice to meet you.',
        ),
        (
          'sumimasen, eki wa doko desu ka?',
          'Excuse me where is the station.',
        ),
        (
          'arigatou gozaimasu',
          'Thank you very much.',
        ),
        (
          'okaikei onegaishimasu',
          'Check please.',
        ),
        (
          'watashi wa aron desu. yoroshiku onegaishimasu.',
          'I am Aron. Nice to meet you.',
        ),
      ];

      for (final (romaji, expected) in romajiCases) {
        final res = await pipeline.translateJaToEn(
          input: romaji,
          fallbackTranslator: noCloudFallback,
        );
        expect(res.output, expected, reason: 'Romaji JP -> EN mismatch for "$romaji"');
      }
    });
  });

  group('Bilingual Translation Accuracy Benchmark (EN -> Polite/Keigo JP)', () {
    test('accurately translates multi-sentence English introductions & travel phrases into Polite & Keigo JP', () async {
      final introPolite = await pipeline.translateEnToJa(
        input: 'Good morning everyone. My name is Arron. Nice to meet you.',
        politenessLevel: PolitenessLevel.polite,
        fallbackTranslator: noCloudFallback,
      );
      expect(
        introPolite.output,
        'おはようございます、みなさん。Arronと申します。よろしくお願いします。',
      );

      final introKeigo = await pipeline.translateEnToJa(
        input: 'Good morning everyone. My name is Arron. Nice to meet you.',
        politenessLevel: PolitenessLevel.formalKeigo,
        fallbackTranslator: noCloudFallback,
      );
      expect(
        introKeigo.output,
        'おはようございます、皆様。Arronと申します。よろしくお願いいたします。',
      );

      const enPoliteCases = <(String, String)>[
        ('Excuse me, where is the station?', 'すみません、駅はどこですか？'),
        ('Where is the pharmacy?', 'すみません、薬局はどこですか？'),
        ('How much is this?', 'これはいくらですか？'),
        ('Check please', 'お会計をお願いします。'),
        ('Do you have green tea?', '緑茶はありますか？'),
        ('I like sushi', 'お寿司が好きです。'),
        ('I would like coffee please', 'コーヒーをお願いします。'),
        ('Thank you very much', 'ありがとうございます。'),
        ('Please speak slowly', 'ゆっくり話してください。'),
        ('I am sorry', '申し訳ありません。'),
      ];

      for (final (en, expectedJa) in enPoliteCases) {
        final res = await pipeline.translateEnToJa(
          input: en,
          politenessLevel: PolitenessLevel.polite,
          fallbackTranslator: noCloudFallback,
        );
        expect(res.output, expectedJa, reason: 'EN -> Polite JP mismatch for "$en"');

        // Verify Kuromoji generates clean Romaji + Hiragana with zero Kanji leaked into Hiragana
        final reading = readingEngine.analyze(res.output);
        expect(reading.romajiText, isNotEmpty);
        expect(reading.hiraganaText, isNotEmpty);
        expect(
          RegExp(r'[\u4E00-\u9FFF]').hasMatch(reading.hiraganaText),
          isFalse,
          reason: 'Kanji leaked into Hiragana reading for "${res.output}": "${reading.hiraganaText}"',
        );
      }
    });
  });
}
