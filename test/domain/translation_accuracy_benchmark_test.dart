import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kotto/domain/models/translation_models.dart';
import 'package:kotto/domain/services/bilingual_clause_pipeline.dart';
import 'package:kotto/domain/services/bundled_lexicon_translator.dart';
import 'package:kotto/domain/services/clause_segmenter.dart';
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

  group('Long Unpunctuated Speech Non-Truncation & Romaji Fidelity', () {
    test('translates exact long unpunctuated EN self-intro without cutoff and renders Konnichiwa', () async {
      const screenshotInput =
          "Hello everyone my name is Aaron Keam Parias I'm an AI engineer intern at Man Machine Interface Nice to meet you everyone";
      final mlKitChunksSeen = <String>[];

      Future<String?> mockClauseMlKit(String clause, TranslationDirection dir) async {
        mlKitChunksSeen.add(clause);
        if (clause.toLowerCase().contains('ai engineer intern')) {
          return '私はMan Machine InterfaceのAIエンジニアインターンです。';
        }
        return null;
      }

      final res = await pipeline.translateEnToJa(
        input: screenshotInput,
        politenessLevel: PolitenessLevel.polite,
        fallbackTranslator: mockClauseMlKit,
      );

      expect(res.output, contains('こんにちは'));
      expect(res.output, contains('Aaron Keam Parias'));
      expect(res.output, contains('AIエンジニアインターン'));
      expect(res.output, contains('よろしくお願いします'));
      expect(mlKitChunksSeen, hasLength(1));
      expect(
        mlKitChunksSeen.single.split(RegExp(r'\s+')).length,
        lessThanOrEqualTo(12),
      );

      final reading = readingEngine.analyze(res.output);
      expect(reading.romajiText, contains('Konnichiwa'));
      expect(reading.romajiText.toLowerCase(), isNot(contains('konnichiha')));
      expect(
        RegExp(r'[\u4E00-\u9FFF]').hasMatch(reading.hiraganaText),
        isFalse,
      );
    });

    test('translates long unpunctuated JA self-intro without cutoff', () async {
      const longJa =
          'おはようございますみなさん私の名前はアロンです東京でAIエンジニアをしていますよろしくお願いします';
      final mlKitChunksSeen = <String>[];

      Future<String?> mockClauseMlKit(String clause, TranslationDirection dir) async {
        mlKitChunksSeen.add(clause);
        if (clause.contains('AIエンジニア')) {
          return 'I work as an AI engineer in Tokyo.';
        }
        return null;
      }

      final res = await pipeline.translateJaToEn(
        input: longJa,
        fallbackTranslator: mockClauseMlKit,
      );

      expect(res.output, contains('Good morning'));
      expect(res.output, contains('Aron'));
      expect(res.output, contains('AI engineer in Tokyo'));
      expect(res.output, contains('Nice to meet you'));
      expect(mlKitChunksSeen, hasLength(1));
      expect(mlKitChunksSeen.single.length, lessThanOrEqualTo(36));
    });

    test('ClauseSegmenter keeps long unpunctuated EN & JA paragraphs within ML Kit safe bounds', () {
      const longEn =
          'Hello everyone my name is Aaron Keam Parias I am an AI engineer intern at Man Machine Interface and I am visiting Tokyo for three weeks because I want to learn more about robotics and meet the engineering team nice to meet you everyone';
      final enClauses = ClauseSegmenter.splitEnglish(
        longEn,
        isKnownIdiom: (_) => false,
      );
      expect(enClauses.length, greaterThanOrEqualTo(4));
      for (final clause in enClauses) {
        final wordCount = clause.trim().split(RegExp(r'\s+')).length;
        expect(
          wordCount,
          lessThanOrEqualTo(15),
          reason: 'EN chunk exceeded 15 words ($wordCount): "$clause"',
        );
      }

      const longJa =
          'おはようございますみなさん私の名前はアロンです東京でロボットと人工知能の研究をしていて今週から新しいプロジェクトに参加する予定ですどうぞよろしくお願いします';
      final jaClauses = ClauseSegmenter.splitJapanese(
        longJa,
        resolvesDirectly: (_) => false,
        isKnownClause: (_) => false,
      );
      expect(jaClauses.length, greaterThanOrEqualTo(3));
      for (final clause in jaClauses) {
        expect(
          clause.trim().length,
          lessThanOrEqualTo(36),
          reason: 'JA chunk exceeded 36 chars (${clause.trim().length}): "$clause"',
        );
      }
    });

    test('preserves Japanese question particles (ですか/ますか) and conjunctions (ですが/ましたが) when segmenting', () {
      final qClauses = ClauseSegmenter.splitJapanese(
        'すみません駅はどこですかお会計をお願いします',
        resolvesDirectly: (_) => false,
        isKnownClause: (_) => false,
      );
      expect(qClauses, contains('駅はどこですか'));
      expect(qClauses, contains('お会計をお願いします'));
      expect(qClauses.any((c) => c.startsWith('か')), isFalse);

      final conjClauses = ClauseSegmenter.splitJapanese(
        '少し高いですがとても美味しいです',
        resolvesDirectly: (_) => false,
        isKnownClause: (_) => false,
      );
      expect(conjClauses.any((c) => c.startsWith('が')), isFalse);
    });

    test('translates Romaji konnichiwa / konbanwa and multi-sentence EN with Excuse me cleanly without duplication', () async {
      final romajiHello = await pipeline.translateJaToEn(
        input: 'konnichiwa. watashi no namae wa aron desu. yoroshiku onegaishimasu.',
        fallbackTranslator: noCloudFallback,
      );
      expect(romajiHello.output, 'Hello. I am Aron. Nice to meet you.');

      final romajiEvening = await pipeline.translateJaToEn(
        input: 'konbanwa. arigatou gozaimasu.',
        fallbackTranslator: noCloudFallback,
      );
      expect(romajiEvening.output, 'Good evening. Thank you very much.');

      final enMulti = await pipeline.translateEnToJa(
        input: 'Hello. Excuse me, where is the station? Thank you very much.',
        politenessLevel: PolitenessLevel.polite,
        fallbackTranslator: noCloudFallback,
      );
      expect(enMulti.output, 'こんにちは。すみません、駅はどこですか？ありがとうございます。');
      expect('すみません'.allMatches(enMulti.output).length, 1);

      final enMultiKeigo = await pipeline.translateEnToJa(
        input: 'Hello. Excuse me, where is the station? Thank you very much.',
        politenessLevel: PolitenessLevel.formalKeigo,
        fallbackTranslator: noCloudFallback,
      );
      expect(enMultiKeigo.output, 'こんにちは。恐れ入りますが、駅はどちらでしょうか？誠にありがとうございます。');
      expect('恐れ入り'.allMatches(enMultiKeigo.output).length, 1);

      final reading = readingEngine.analyze(enMulti.output);
      expect(reading.romajiText, contains('Konnichiwa'));
      expect(reading.romajiText.toLowerCase(), isNot(contains('konnichiha')));
    });

    test('translates exact natural-flow screenshot self-intro without orphan "as" or "Tokyo" fragments', () async {
      const input =
          'Hello everyone, my name is Aaron Kimper, as I am AI Engineer intern at Man Machine Interface here at Japan Tokyo. Nice to meeting you all.';
      final mlKitChunksSeen = <String>[];

      Future<String?> mockMlKit(String clause, TranslationDirection dir) async {
        mlKitChunksSeen.add(clause);
        if (clause.contains('AI Engineer intern')) {
          return '東京のMan Machine InterfaceでAIエンジニアのインターンをしています。';
        }
        return null;
      }

      final res = await pipeline.translateEnToJa(
        input: input,
        politenessLevel: PolitenessLevel.polite,
        fallbackTranslator: mockMlKit,
      );

      // Must NOT emit orphan "as" -> "のようにです。" or orphan "Tokyo" -> "東京です。"
      expect(mlKitChunksSeen, hasLength(1));
      expect(mlKitChunksSeen.single, contains('Japan Tokyo'));
      expect(res.output, isNot(contains('のように')));
      expect(res.output, isNot(contains('東京です')));
      expect(res.output, isNot(contains('あなたに会えて')));
      expect(res.output, contains('こんにちは、みなさん。'));
      expect(res.output, contains('Aaron Kimperと申します。'));
      expect(res.output, contains('みなさん、よろしくお願いします。'));

      final reading = readingEngine.analyze(res.output);
      expect(reading.romajiText, startsWith('Konnichiwa, minasan. Aaron Kimper to'));
      expect(reading.romajiText, contains('. Minasan, yoroshiku onegai shimasu.'));
    });
  });
}
