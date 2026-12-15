import 'package:flutter_test/flutter_test.dart';
import 'package:kotto/domain/models/translation_models.dart';
import 'package:kotto/domain/services/japanese_morph_tokenizer.dart';
import 'package:kotto/domain/services/japanese_politeness_engine.dart';

void main() {
  late JapanesePolitenessEngine engine;

  setUpAll(() async {
    final tokenizer = await JapaneseMorphTokenizer.build();
    engine = JapanesePolitenessEngine(tokenizer: tokenizer);
  });

  group('JapanesePolitenessEngine', () {
    test('converts casual lexical expressions to mandatory polite Japanese', () {
      expect(
        engine.enforce('ありがとう', PolitenessLevel.polite),
        'ありがとうございます。',
      );
      expect(
        engine.enforce('ごめんね', PolitenessLevel.polite),
        'すみません。',
      );
      expect(
        engine.enforce('おはよう', PolitenessLevel.polite),
        'おはようございます。',
      );
      expect(
        engine.enforce('わかった', PolitenessLevel.polite),
        'わかりました。',
      );
    });

    test('converts plain copula, verbs, and adjectives into desu/masu', () {
      expect(
        engine.enforce('駅はどこだ？', PolitenessLevel.polite),
        '駅はどこですか？',
      );
      expect(
        engine.enforce('ラーメンを食べる', PolitenessLevel.polite),
        'ラーメンを食べます。',
      );
      expect(
        engine.enforce('とてもおいしい', PolitenessLevel.polite),
        'とてもおいしいです。',
      );
      expect(
        engine.enforce('これは高いじゃない', PolitenessLevel.polite),
        'これは高いではありません。',
      );
      expect(
        engine.enforce('コーヒーを飲んだ', PolitenessLevel.polite),
        'コーヒーを飲んだのです。',
      );
      expect(
        engine.enforce('ラーメンを食べたい', PolitenessLevel.polite),
        'ラーメンを食べたいです。',
      );
      expect(
        engine.enforce('明日は雨が降るでしょう。', PolitenessLevel.polite),
        '明日は雨が降るでしょう。',
      );
    });

    test('upgrades polite forms to Formal Keigo deterministically', () {
      expect(
        engine.enforce('ありがとう', PolitenessLevel.formalKeigo),
        '誠にありがとうございます。',
      );
      expect(
        engine.enforce('わかりました', PolitenessLevel.formalKeigo),
        'かしこまりました。',
      );
      expect(
        engine.enforce('駅はどこですか？', PolitenessLevel.formalKeigo),
        '駅はどこでしょうか？',
      );
      expect(
        engine.enforce('ゆっくり話してください', PolitenessLevel.formalKeigo),
        'ゆっくり話していただけますでしょうか。',
      );
    });

    test('is strictly idempotent across repeated invocations', () {
      const samples = [
        'すみません、駅はどこですか？',
        'ありがとうございます。',
        'お会計をお願いします。',
        'ラーメンを食べる',
        'ごめん',
      ];
      for (final level in PolitenessLevel.values) {
        for (final sample in samples) {
          final once = engine.enforce(sample, level);
          final twice = engine.enforce(once, level);
          expect(twice, once, reason: 'Failed idempotency for "$sample" ($level)');
        }
      }
    });
  });
}
