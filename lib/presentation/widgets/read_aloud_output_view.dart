import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/theme/kotto_theme.dart';
import '../../domain/models/translation_models.dart';
import 'translated_result_card.dart';

/// Switches cleanly between idle prompt, live on-device transcript,
/// translating indicator, and the Romaji/Hiragana read-aloud card.
class ReadAloudOutputView extends StatelessWidget {
  const ReadAloudOutputView({
    super.key,
    required this.direction,
    required this.politenessLevel,
    required this.status,
    required this.result,
    required this.isSaved,
    required this.voiceLabel,
    required this.onStarterSelected,
    required this.onPlayNormal,
    required this.onPlaySlow,
    required this.onStopSpeaking,
    required this.onToggleSave,
    required this.onClear,
  });

  final TranslationDirection direction;
  final PolitenessLevel politenessLevel;
  final InterpreterStatus status;
  final TranslationResult? result;
  final bool isSaved;
  final String voiceLabel;
  final ValueChanged<String> onStarterSelected;
  final VoidCallback onPlayNormal;
  final VoidCallback onPlaySlow;
  final VoidCallback onStopSpeaking;
  final VoidCallback onToggleSave;
  final VoidCallback onClear;

  static const List<String> _enStarters = [
    'Excuse me, where is the station?',
    'Thank you very much',
    'Check please',
    'Please speak slowly',
  ];

  static const List<String> _jaStarters = [
    'すみません、駅はどこですか？',
    'ありがとうございます。',
    'お会計をお願いします。',
  ];

  @override
  Widget build(BuildContext context) {
    if (status is InterpreterListening) {
      final listening = status as InterpreterListening;
      return _ListeningTranscriptView(
        direction: direction,
        partialTranscript: listening.partialTranscript,
      );
    }

    if (status is InterpreterTranslating) {
      return const _TranslatingView();
    }

    final current = result;
    if (current == null) {
      return _IdlePromptView(
        direction: direction,
        politenessLevel: politenessLevel,
        starters: direction == TranslationDirection.enToJa
            ? _enStarters
            : _jaStarters,
        onStarterSelected: onStarterSelected,
      );
    }

    return TranslatedResultCard(
      result: current,
      status: status,
      isSaved: isSaved,
      voiceLabel: voiceLabel,
      onPlayNormal: onPlayNormal,
      onPlaySlow: onPlaySlow,
      onStopSpeaking: onStopSpeaking,
      onToggleSave: onToggleSave,
      onClear: onClear,
    );
  }
}

class _IdlePromptView extends StatelessWidget {
  const _IdlePromptView({
    required this.direction,
    required this.politenessLevel,
    required this.starters,
    required this.onStarterSelected,
  });

  final TranslationDirection direction;
  final PolitenessLevel politenessLevel;
  final List<String> starters;
  final ValueChanged<String> onStarterSelected;

  @override
  Widget build(BuildContext context) {
    final isToJa = direction == TranslationDirection.enToJa;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        SvgPicture.asset(
          'assets/brand/kotto_mark.svg',
          width: 34,
          height: 34,
          semanticsLabel: 'Kotto emblem',
        ),
        const SizedBox(height: 18),
        Text(
          isToJa
              ? 'Speak or type in English.\nRead polite Japanese aloud.'
              : 'Speak or type in Japanese.\nInstant local English output.',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 10),
        Text(
          isToJa
              ? '${politenessLevel.description}. Output always shows Romaji and Hiragana for effortless pronunciation.'
              : '100% on-device translation with Romaji and Hiragana breakdown.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 28),
        Text(
          'TRY A PHRASE OFFLINE',
          style: Theme.of(context).textTheme.labelSmall,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: starters.map((phrase) {
            return ActionChip(
              label: Text(
                phrase,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: KottoColors.inkPrimary,
                ),
              ),
              backgroundColor: KottoColors.surface,
              side: const BorderSide(color: KottoColors.border),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              onPressed: () {
                HapticFeedback.selectionClick();
                onStarterSelected(phrase);
              },
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _ListeningTranscriptView extends StatelessWidget {
  const _ListeningTranscriptView({
    required this.direction,
    required this.partialTranscript,
  });

  final TranslationDirection direction;
  final String partialTranscript;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: KottoColors.cobalt,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'LISTENING ON-DEVICE · ${direction.sourceLabel.toUpperCase()}',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: KottoColors.cobalt,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            partialTranscript.isEmpty ? 'Listening now...' : partialTranscript,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: partialTranscript.isEmpty
                      ? KottoColors.inkMuted
                      : KottoColors.inkPrimary,
                ),
          ),
        ],
      ),
    );
  }
}

class _TranslatingView extends StatelessWidget {
  const _TranslatingView();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Row(
        children: [
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: KottoColors.cobalt,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            'Translating locally...',
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: KottoColors.inkSecondary,
                ),
          ),
        ],
      ),
    );
  }
}
