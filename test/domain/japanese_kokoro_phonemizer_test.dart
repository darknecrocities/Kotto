import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kotto/domain/services/japanese_kokoro_phonemizer.dart';

void main() {
  test('emits valid Kokoro IPA phonemes where every rune exists in tokens.txt', () {
    final tokenFile = File('assets/models/kokoro/tokens.txt');
    final allowedCodepoints = <int>{};
    if (tokenFile.existsSync()) {
      for (final line in tokenFile.readAsLinesSync()) {
        if (line.isEmpty) continue;
        allowedCodepoints.add(line.runes.first);
      }
    }

    const samples = [
      'すみません、 えき は どこ です か？',
      'ありがとう ございます。',
      'おそれいります が、 えき は どちら でしょう か？',
      'ちょっと まって ください。',
      'とうきょう へ いきます。',
    ];

    for (final sample in samples) {
      final ipa = JapaneseKokoroPhonemizer.toKokoroIpa(sample);
      expect(ipa, isNotEmpty);
      final codepoints = JapaneseKokoroPhonemizer.toCodepoints(sample);
      expect(codepoints, isNotEmpty);

      if (allowedCodepoints.isNotEmpty) {
        for (final cp in codepoints) {
          expect(
            allowedCodepoints.contains(cp),
            isTrue,
            reason:
                'Codepoint U+${cp.toRadixString(16)} (${String.fromCharCode(cp)}) in "$ipa" is not in Kokoro tokens.txt',
          );
        }
      }
    }

    expect(
      JapaneseKokoroPhonemizer.toKokoroIpa('えき は どこ です か？'),
      contains('wa'),
    );
  });
}
