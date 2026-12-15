import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/kotto_theme.dart';
import '../../domain/models/translation_models.dart';

/// Minimalist direction switcher paired with mandatory Japanese politeness selector.
class LanguagePolitenessBar extends StatelessWidget {
  const LanguagePolitenessBar({
    super.key,
    required this.direction,
    required this.politenessLevel,
    required this.onSwapDirection,
    required this.onPolitenessChanged,
  });

  final TranslationDirection direction;
  final PolitenessLevel politenessLevel;
  final VoidCallback onSwapDirection;
  final ValueChanged<PolitenessLevel> onPolitenessChanged;

  @override
  Widget build(BuildContext context) {
    final isTargetJapanese = direction == TranslationDirection.enToJa;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: KottoColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: KottoColors.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  direction.sourceLabel,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: KottoColors.inkPrimary,
                      ),
                ),
              ),
              Semantics(
                button: true,
                label: 'Swap translation languages',
                child: Material(
                  color: KottoColors.surfaceTinted,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onSwapDirection();
                    },
                    child: const SizedBox(
                      width: 48,
                      height: 44,
                      child: Icon(
                        LucideIcons.arrowLeftRight,
                        size: 18,
                        color: KottoColors.cobalt,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  direction.targetLabel,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: KottoColors.cobalt,
                      ),
                ),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: KottoMotion.transition,
          curve: KottoMotion.panel,
          child: isTargetJapanese
              ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: _PolitenessSelector(
                    selected: politenessLevel,
                    onChanged: onPolitenessChanged,
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

class _PolitenessSelector extends StatelessWidget {
  const _PolitenessSelector({
    required this.selected,
    required this.onChanged,
  });

  final PolitenessLevel selected;
  final ValueChanged<PolitenessLevel> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: KottoColors.surfaceTinted,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: KottoColors.border),
      ),
      child: Row(
        children: PolitenessLevel.values.map((level) {
          final active = level == selected;
          return Expanded(
            child: Semantics(
              button: true,
              selected: active,
              label: '${level.shortLabel} ${level.japaneseTag}',
              child: GestureDetector(
                onTap: () {
                  if (!active) {
                    HapticFeedback.selectionClick();
                    onChanged(level);
                  }
                },
                child: AnimatedContainer(
                  duration: KottoMotion.tactile,
                  curve: KottoMotion.spring,
                  constraints: const BoxConstraints(minHeight: 40),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: active ? KottoColors.cobalt : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        LucideIcons.shieldCheck,
                        size: 14,
                        color: active
                            ? KottoColors.canvas
                            : KottoColors.inkSecondary,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          '${level.shortLabel} · ${level.japaneseTag}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: active
                                ? KottoColors.canvas
                                : KottoColors.inkSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
