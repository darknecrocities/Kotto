import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kotto/data/speech/on_device_speech_service.dart';
import 'package:kotto/data/translation/local_llm_translator.dart';
import 'package:kotto/domain/models/translation_models.dart';
import 'package:kotto/domain/services/bilingual_clause_pipeline.dart';
import 'package:kotto/domain/services/bundled_lexicon_translator.dart';
import 'package:kotto/domain/services/japanese_morph_tokenizer.dart';
import 'package:kotto/domain/services/japanese_politeness_engine.dart';
import 'package:kotto/domain/services/japanese_reading_engine.dart';

void main() {
  late BilingualClausePipeline pipeline;
  late JapaneseReadingEngine readingEngine;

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

  group('Unbiased Multi-Scenario JP -> EN Accuracy Audit', () {
    test('does NOT hijack non-name "私は<X>です" sentences as person names', () async {
      final mlKitStub = <String, String>{
        '私は学生です': 'I am a student.',
        '私は元気です': 'I am fine.',
        '私は日本人です': 'I am Japanese.',
        '私はAIエンジニアです': 'I am an AI engineer.',
        '私はインターンです': 'I am an intern.',
        '私は大丈夫です': 'I am okay.',
        '私は会社員です': 'I am a company employee.',
      };

      Future<String?> mockMlKit(String clause, TranslationDirection dir) async {
        final key = clause.replaceAll(RegExp(r'[。？！?!、\s]'), '');
        return mlKitStub[key];
      }

      for (final entry in mlKitStub.entries) {
        final res = await pipeline.translateJaToEn(
          input: '${entry.key}。',
          fallbackTranslator: mockMlKit,
        );
        expect(
          res.output,
          entry.value,
          reason: 'JP->EN hijacked "${entry.key}。" as a name: got "${res.output}"',
        );
      }
    });

    test('still translates genuine Japanese self-introductions accurately', () async {
      Future<String?> noFallback(String clause, TranslationDirection dir) async =>
          null;

      const nameCases = <(String, String)>[
        ('私の名前はアロンです。', 'I am Aron.'),
        ('アロンと申します。', 'I am Aron.'),
        ('私はアライスさん、よろしくお願いします。', 'I am Araisu. Nice to meet you.'),
        ('私はタロウです。よろしくお願いします。', 'I am Tarō. Nice to meet you.'),
        ('私は、私は、アロンと申します。', 'I am Aron.'),
      ];

      for (final (ja, expected) in nameCases) {
        final res = await pipeline.translateJaToEn(
          input: ja,
          fallbackTranslator: noFallback,
        );
        expect(res.output, expected, reason: 'Failed for "$ja"');
      }
    });

    test('handles diverse real-world JP -> EN scenarios (transit, dining, workplace, shopping, medical)', () async {
      final mlKitStub = <String, String>{
        'この電車は新宿に行きますか': 'Does this train go to Shinjuku?',
        'クレジットカードは使えますか': 'Can I use a credit card?',
        '英語のメニューはありますか': 'Do you have an English menu?',
        '今日の会議は何時からですか': 'What time does today\'s meeting start?',
        '具合が悪いです': 'I do not feel well.',
        '病院はどこですか': 'Where is the hospital?',
      };

      Future<String?> mockMlKit(String clause, TranslationDirection dir) async {
        final key = clause.replaceAll(RegExp(r'[。？！?!、\s]'), '');
        return mlKitStub[key];
      }

      final transit = await pipeline.translateJaToEn(
        input: 'すみません、この電車は新宿に行きますか？',
        fallbackTranslator: mockMlKit,
      );
      expect(transit.output, contains('Excuse me'));
      expect(transit.output, contains('Shinjuku'));

      final workplace = await pipeline.translateJaToEn(
        input: 'お疲れ様です。今日の会議は何時からですか？',
        fallbackTranslator: mockMlKit,
      );
      expect(workplace.output, contains('Thank you for your hard work'));
      expect(workplace.output, contains('meeting'));

      final medical = await pipeline.translateJaToEn(
        input: 'すみません。具合が悪いです。病院はどこですか？',
        fallbackTranslator: mockMlKit,
      );
      expect(medical.output, contains('Excuse me'));
      expect(medical.output, contains('not feel well'));
      expect(medical.output, contains('hospital'));

      final shopping = await pipeline.translateJaToEn(
        input: 'クレジットカードは使えますか？',
        fallbackTranslator: mockMlKit,
      );
      expect(shopping.output, 'Can I pay by credit card?');
    });

    test('trimAndNormalizePcm16 trims leading/trailing silence and normalizes quiet speech', () {
      // 1.0s silence + 0.5s quiet voice (0.15 amplitude) + 1.0s silence @ 16kHz
      const totalSamples = 16000 + 8000 + 16000;
      final bytes = Uint8List(totalSamples * 2);
      final view = ByteData.view(bytes.buffer);
      for (var i = 16000; i < 24000; i++) {
        final sample = ((i.isEven ? 1 : -1) * (0.15 * 32767)).round();
        view.setInt16(i * 2, sample, Endian.little);
      }

      final processed = trimAndNormalizePcm16(bytes);
      // Should strip dead silence (2.5s -> ~0.9s with 200ms padding each side)
      expect(processed.length, lessThan(20000));
      expect(processed.length, greaterThan(8000));
      // Should normalize peak from 0.15 up toward ~0.85 without clipping
      final maxAmp = processed.fold<double>(
        0.0,
        (m, v) => v.abs() > m ? v.abs() : m,
      );
      expect(maxAmp, greaterThan(0.7));
      expect(maxAmp, lessThanOrEqualTo(1.0));
    });

    test('handles diverse EN -> Polite/Keigo JP scenarios with clean Romaji & Hiragana', () async {
      final mlKitStub = <String, String>{
        'does this train go to shinjuku': 'この電車は新宿に行きますか？',
        'can i pay by credit card': 'クレジットカードで支払えますか？',
        'i do not feel well': '具合が悪いです。',
      };

      Future<String?> mockMlKit(String clause, TranslationDirection dir) async {
        final key = clause
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        return mlKitStub[key];
      }

      final transit = await pipeline.translateEnToJa(
        input: 'Excuse me, does this train go to Shinjuku?',
        politenessLevel: PolitenessLevel.polite,
        fallbackTranslator: mockMlKit,
      );
      expect(transit.output, contains('すみません'));
      expect(transit.output, contains('新宿'));
      final reading = readingEngine.analyze(transit.output);
      expect(RegExp(r'[\u4E00-\u9FFF]').hasMatch(reading.hiraganaText), isFalse);
      expect(reading.romajiText, isNotEmpty);

      final shopping = await pipeline.translateEnToJa(
        input: 'Can I pay by credit card? Thank you.',
        politenessLevel: PolitenessLevel.formalKeigo,
        fallbackTranslator: mockMlKit,
      );
      expect(shopping.output, contains('クレジットカード'));
      expect(shopping.output, contains('誠にありがとうございます'));
    });

    test('sanitizeSenseVoiceOutput strips rich metadata tags and stutter loops', () {
      expect(
        sanitizeSenseVoiceOutput(
          '<|ja|><|NEUTRAL|><|Speech|><|withitn|>はじめまして、アロンです。フィリピンから来ました。',
        ),
        'はじめまして、アロンです。フィリピンから来ました。',
      );
      expect(
        sanitizeSenseVoiceOutput(
          '<|en|><|HAPPY|><|Speech|>Hello everyone, nice to meet you.',
        ),
        'Hello everyone, nice to meet you.',
      );
    });

    test('LocalLlmPromptBuilder builds strict politeness prompts and cleans chatter', () {
      expect(
        LocalLlmPromptBuilder.systemPrompt(
          direction: TranslationDirection.enToJa,
          politenessLevel: PolitenessLevel.polite,
        ),
        contains('丁寧語'),
      );
      expect(
        LocalLlmPromptBuilder.systemPrompt(
          direction: TranslationDirection.enToJa,
          politenessLevel: PolitenessLevel.formalKeigo,
        ),
        contains('敬語'),
      );
      expect(
        LocalLlmPromptBuilder.cleanOutput('「ありがとうございます。」<|im_end|>\nNote: polite form'),
        'ありがとうございます。',
      );
    });
  });
}
