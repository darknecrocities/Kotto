import 'package:flutter/material.dart';

import '../../core/theme/kotto_theme.dart';

/// Computes mora-weighted speaking windows [start, end] in [0.0, 1.0]
/// so word-by-word highlighting tracks Japanese speech cadence accurately.
List<(double, double)> computeMoraWordWindows(List<String> words) {
  if (words.isEmpty) return const [];
  final weights = words.map(_moraWeight).toList();
  final total = weights.fold<double>(0.0, (a, b) => a + b);
  if (total <= 0) {
    final step = 1.0 / words.length;
    return List.generate(words.length, (i) => (i * step, (i + 1) * step));
  }

  final windows = <(double, double)>[];
  var cursor = 0.0;
  for (final w in weights) {
    final start = cursor / total;
    cursor += w;
    final end = cursor / total;
    windows.add((start, end));
  }
  return windows;
}

int activeWordIndexForProgress(
  List<(double, double)> windows,
  double progress,
) {
  if (windows.isEmpty) return -1;
  final clamped = progress.clamp(0.0, 1.0);
  for (var i = 0; i < windows.length; i++) {
    final (start, end) = windows[i];
    if (clamped >= start && clamped < end) return i;
  }
  return windows.length - 1;
}

double _moraWeight(String token) {
  var weight = 0.0;
  const smallKana = 'ゃゅょぁぃぅぇぉャュョァィゥェォ';
  for (final rune in token.runes) {
    final ch = String.fromCharCode(rune);
    if (ch == '、' || ch == ',') {
      weight += 1.6;
    } else if (ch == '。' || ch == '？' || ch == '！' || ch == '.' || ch == '?' || ch == '!') {
      weight += 1.0;
    } else if (smallKana.contains(ch)) {
      weight += 0.15;
    } else {
      weight += 1.0;
    }
  }
  return weight < 0.8 ? 0.8 : weight;
}

/// Live animated word-by-word register for Romaji and Hiragana read-aloud.
class AnimatedWordReadout extends StatelessWidget {
  const AnimatedWordReadout({
    super.key,
    required this.text,
    required this.timingSourceText,
    required this.isSpeaking,
    required this.speakingProgress,
    required this.baseStyle,
    required this.activeColor,
    required this.activeFill,
    this.dimmedOpacity = 0.38,
  });

  final String text;
  final String timingSourceText;
  final bool isSpeaking;
  final double speakingProgress;
  final TextStyle baseStyle;
  final Color activeColor;
  final Color activeFill;
  final double dimmedOpacity;

  @override
  Widget build(BuildContext context) {
    final displayWords = text
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (displayWords.isEmpty) return const SizedBox.shrink();

    final timingWords = timingSourceText
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final windows = computeMoraWordWindows(
      timingWords.length == displayWords.length ? timingWords : displayWords,
    );
    final activeIdx = isSpeaking
        ? activeWordIndexForProgress(windows, speakingProgress)
        : -1;

    return Semantics(
      label: text,
      child: Wrap(
        spacing: 5,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: List.generate(displayWords.length, (i) {
          final isCurrent = isSpeaking && i == activeIdx;
          final isUpcoming = isSpeaking && i > activeIdx;

          return AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: KottoMotion.spring,
            padding: EdgeInsets.symmetric(
              horizontal: isCurrent ? 7 : 2,
              vertical: isCurrent ? 2 : 1,
            ),
            decoration: BoxDecoration(
              color: isCurrent ? activeFill : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: isCurrent
                  ? Border.all(color: KottoColors.cobaltSoft, width: 1)
                  : null,
            ),
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 140),
              opacity: isUpcoming ? dimmedOpacity : 1.0,
              child: Text(
                displayWords[i],
                style: baseStyle.copyWith(
                  color: isCurrent ? activeColor : baseStyle.color,
                  fontWeight: isCurrent ? FontWeight.w700 : baseStyle.fontWeight,
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}
