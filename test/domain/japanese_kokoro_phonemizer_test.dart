import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kotto/data/tts/kokoro_isolate_worker.dart';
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

  test('splitKanaForStreaming splits long Japanese utterances into low-latency chunks <= 26 chars', () {
    const longKana =
        'こんにちは、みなさん。わたし の なまえ は あろん です。とうきょう で いんたーん を しています。よろしく おねがいします。';
    final chunks = splitKanaForStreaming(longKana);
    expect(chunks.length, greaterThanOrEqualTo(4));
    expect(chunks.first, 'こんにちは、みなさん。');
    for (final chunk in chunks) {
      expect(chunk.length, lessThanOrEqualTo(26), reason: 'Chunk too long: "$chunk"');
    }
  });

  test('encodePcmFloat32ToWav produces valid RIFF/WAVE PCM16 header and samples in memory', () {
    final samples = Float32List.fromList([0.0, 0.5, -0.5, 1.0, -1.0]);
    final wav = encodePcmFloat32ToWav(samples, 24000);
    expect(wav.length, 44 + samples.length * 2);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
    expect(String.fromCharCodes(wav.sublist(36, 40)), 'data');
    final view = ByteData.view(wav.buffer);
    expect(view.getUint32(24, Endian.little), 24000);
    expect(view.getUint16(34, Endian.little), 16);
    expect(view.getInt16(44, Endian.little), 0);
    expect(view.getInt16(50, Endian.little), 32767);
    expect(view.getInt16(52, Endian.little), -32767);
  });
}
