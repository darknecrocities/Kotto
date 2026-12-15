import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/kotto_theme.dart';
import '../../domain/models/translation_models.dart';
import 'animated_word_readout.dart';

/// Displays a completed translation with Hero Romaji, spaced Hiragana,
/// soft Kanji reference (with fullscreen show-to-local card), and 1.0x/0.75x audio controls.
class TranslatedResultCard extends StatelessWidget {
  const TranslatedResultCard({
    super.key,
    required this.result,
    required this.status,
    required this.isSaved,
    required this.voiceLabel,
    required this.onPlayNormal,
    required this.onPlaySlow,
    required this.onStopSpeaking,
    required this.onToggleSave,
    required this.onClear,
  });

  final TranslationResult result;
  final InterpreterStatus status;
  final bool isSaved;
  final String voiceLabel;
  final VoidCallback onPlayNormal;
  final VoidCallback onPlaySlow;
  final VoidCallback onStopSpeaking;
  final VoidCallback onToggleSave;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final isToJa = result.direction == TranslationDirection.enToJa;
    final reading = result.japaneseReading;
    final speaking =
        status is InterpreterSpeaking ? status as InterpreterSpeaking : null;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: KottoColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: KottoColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSourceHeader(context),
          Text(
            result.sourceText,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: KottoColors.inkSecondary,
                ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Divider(),
          ),
          _buildTargetMetaRow(context, isToJa),
          const SizedBox(height: 12),
          if (isToJa && reading != null)
            _JapaneseReadAloudSection(
              reading: reading,
              isSpeaking: speaking != null,
              speakingProgress: speaking?.progress ?? 0.0,
            )
          else
            _EnglishOutputSection(
              result: result,
              reading: reading,
              isSpeaking: speaking != null,
              speakingProgress: speaking?.progress ?? 0.0,
            ),
          const SizedBox(height: 20),
          _buildPlaybackRow(speaking),
          const SizedBox(height: 10),
          Text(
            speaking != null
                ? 'Speaking · ${speaking.engineLabel}'
                : 'Voice · $voiceLabel',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: speaking != null
                      ? KottoColors.cobalt
                      : KottoColors.inkMuted,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildSourceHeader(BuildContext context) {
    return Row(
      children: [
        Text(
          result.direction.sourceLabel.toUpperCase(),
          style: Theme.of(context).textTheme.labelSmall,
        ),
        const Spacer(),
        IconButton(
          tooltip: 'Clear translation',
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          onPressed: onClear,
          icon: const Icon(
            LucideIcons.x,
            size: 18,
            color: KottoColors.inkMuted,
          ),
        ),
      ],
    );
  }

  Widget _buildTargetMetaRow(BuildContext context, bool isToJa) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: KottoColors.surfaceTinted,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            isToJa
                ? '${result.politenessLevel.shortLabel.toUpperCase()} · ${result.politenessLevel.japaneseTag}'
                : 'ENGLISH · ${result.sourceEngine.label.toUpperCase()}',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: KottoColors.cobalt,
                ),
          ),
        ),
        const Spacer(),
        IconButton(
          tooltip: isSaved ? 'Remove from saved' : 'Save phrase',
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          onPressed: () {
            HapticFeedback.selectionClick();
            onToggleSave();
          },
          icon: Icon(
            LucideIcons.bookmark,
            size: 19,
            color: isSaved ? KottoColors.cobalt : KottoColors.inkMuted,
          ),
        ),
      ],
    );
  }

  Widget _buildPlaybackRow(InterpreterSpeaking? speaking) {
    final isNormalActive = speaking != null && speaking.speed >= 0.9;
    final isSlowActive = speaking != null && speaking.speed < 0.9;

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _VoiceActionButton(
          primary: true,
          active: isNormalActive,
          icon: isNormalActive ? LucideIcons.square : LucideIcons.volume2,
          label: isNormalActive ? 'Stop' : 'Listen',
          onTap: () {
            HapticFeedback.selectionClick();
            isNormalActive ? onStopSpeaking() : onPlayNormal();
          },
        ),
        _VoiceActionButton(
          primary: false,
          active: isSlowActive,
          icon: isSlowActive ? LucideIcons.square : LucideIcons.gauge,
          label: isSlowActive ? 'Stop' : 'Slow 0.75x',
          onTap: () {
            HapticFeedback.selectionClick();
            isSlowActive ? onStopSpeaking() : onPlaySlow();
          },
        ),
      ],
    );
  }
}

class _JapaneseReadAloudSection extends StatelessWidget {
  const _JapaneseReadAloudSection({
    required this.reading,
    required this.isSpeaking,
    required this.speakingProgress,
  });

  final JapaneseReading reading;
  final bool isSpeaking;
  final double speakingProgress;

  @override
  Widget build(BuildContext context) {
    final romajiBase = Theme.of(context).textTheme.headlineMedium?.copyWith(
          color: KottoColors.inkPrimary,
        ) ??
        const TextStyle(
          fontSize: 25,
          fontWeight: FontWeight.w600,
          color: KottoColors.inkPrimary,
        );

    const hiraganaBase = TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w500,
      height: 1.5,
      letterSpacing: 0.35,
      color: KottoColors.cobalt,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('READ ALOUD · ROMAJI', style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 6),
        AnimatedWordReadout(
          text: reading.romajiText,
          timingSourceText: reading.hiraganaText,
          isSpeaking: isSpeaking,
          speakingProgress: speakingProgress,
          baseStyle: romajiBase,
          activeColor: KottoColors.cobalt,
          activeFill: KottoColors.surfaceTinted,
        ),
        const SizedBox(height: 14),
        Text(
          'HIRAGANA · ひらがな',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: KottoColors.cobalt,
              ),
        ),
        const SizedBox(height: 6),
        AnimatedWordReadout(
          text: reading.hiraganaText,
          timingSourceText: reading.hiraganaText,
          isSpeaking: isSpeaking,
          speakingProgress: speakingProgress,
          baseStyle: hiraganaBase,
          activeColor: KottoColors.cobaltDeep,
          activeFill: KottoColors.surfaceTinted,
        ),
        const SizedBox(height: 16),
        _KanjiReferenceStrip(reading: reading),
      ],
    );
  }
}

class _KanjiReferenceStrip extends StatelessWidget {
  const _KanjiReferenceStrip({required this.reading});

  final JapaneseReading reading;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: KottoColors.canvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: KottoColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'JAPANESE REFERENCE',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                const SizedBox(height: 4),
                SelectableText(
                  reading.kanjiText,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: KottoColors.inkSecondary,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Copy Japanese',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: reading.kanjiText));
              HapticFeedback.selectionClick();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Copied Japanese text'),
                  duration: Duration(seconds: 1),
                ),
              );
            },
            icon: const Icon(
              LucideIcons.copy,
              size: 17,
              color: KottoColors.inkSecondary,
            ),
          ),
          IconButton(
            tooltip: 'Show large to local speaker',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            onPressed: () => _openShowCard(context, reading),
            icon: const Icon(
              LucideIcons.maximize2,
              size: 17,
              color: KottoColors.cobalt,
            ),
          ),
        ],
      ),
    );
  }

  void _openShowCard(BuildContext context, JapaneseReading reading) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        backgroundColor: KottoColors.cobalt,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Align(
                  alignment: Alignment.topRight,
                  child: IconButton(
                    tooltip: 'Close display card',
                    constraints:
                        const BoxConstraints(minWidth: 48, minHeight: 48),
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(
                      LucideIcons.x,
                      color: KottoColors.canvas,
                      size: 26,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  reading.kanjiText,
                  style: const TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w600,
                    height: 1.38,
                    color: KottoColors.canvas,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  reading.hiraganaText,
                  style: TextStyle(
                    fontSize: 20,
                    height: 1.5,
                    color: KottoColors.canvas.withValues(alpha: 0.85),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  reading.romajiText,
                  style: TextStyle(
                    fontSize: 16,
                    color: KottoColors.canvas.withValues(alpha: 0.72),
                  ),
                ),
                const Spacer(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EnglishOutputSection extends StatelessWidget {
  const _EnglishOutputSection({
    required this.result,
    required this.reading,
    required this.isSpeaking,
    required this.speakingProgress,
  });

  final TranslationResult result;
  final JapaneseReading? reading;
  final bool isSpeaking;
  final double speakingProgress;

  @override
  Widget build(BuildContext context) {
    final baseStyle = Theme.of(context).textTheme.headlineMedium ??
        const TextStyle(fontSize: 25, fontWeight: FontWeight.w600);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedWordReadout(
          text: result.outputText,
          timingSourceText: result.outputText,
          isSpeaking: isSpeaking,
          speakingProgress: speakingProgress,
          baseStyle: baseStyle,
          activeColor: KottoColors.cobalt,
          activeFill: KottoColors.surfaceTinted,
        ),
        if (reading != null && reading!.romajiText.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            '${reading!.romajiText}  ·  ${reading!.hiraganaText}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ],
    );
  }
}

class _VoiceActionButton extends StatelessWidget {
  const _VoiceActionButton({
    required this.primary,
    required this.active,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final bool primary;
  final bool active;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fill = primary
        ? (active ? KottoColors.cobaltDeep : KottoColors.cobalt)
        : (active ? KottoColors.surfaceTinted : KottoColors.surface);
    final fg = primary ? KottoColors.canvas : KottoColors.cobalt;

    return Material(
      color: fill,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: primary
                ? null
                : Border.all(
                    color: active ? KottoColors.cobalt : KottoColors.borderStrong,
                  ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: fg),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
