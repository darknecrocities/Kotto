import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/kotto_theme.dart';
import '../../domain/models/translation_models.dart';

/// Ergonomic bottom thumb-arc dual-speaker live voice dock:
/// One tap to speak English (EN -> Polite JP) or record Japanese (JP -> EN),
/// with optional Continuous auto-handoff conversation mode and inline Romaji/text composer.
class LiveVoiceDock extends StatefulWidget {
  const LiveVoiceDock({
    super.key,
    required this.direction,
    required this.status,
    required this.autoSpeak,
    required this.continuousMode,
    required this.textMode,
    required this.onSpeakAs,
    required this.onToggleAutoSpeak,
    required this.onToggleContinuous,
    required this.onToggleTextMode,
    required this.onSubmitText,
  });

  final TranslationDirection direction;
  final InterpreterStatus status;
  final bool autoSpeak;
  final bool continuousMode;
  final bool textMode;
  final ValueChanged<TranslationDirection> onSpeakAs;
  final VoidCallback onToggleAutoSpeak;
  final VoidCallback onToggleContinuous;
  final ValueChanged<bool> onToggleTextMode;
  final ValueChanged<String> onSubmitText;

  @override
  State<LiveVoiceDock> createState() => _LiveVoiceDockState();
}

class _LiveVoiceDockState extends State<LiveVoiceDock> {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  @override
  void didUpdateWidget(covariant LiveVoiceDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.textMode && !oldWidget.textMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _handleSend() {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    HapticFeedback.selectionClick();
    widget.onSubmitText(text);
    _textController.clear();
    _focusNode.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final listening = widget.status is InterpreterListening
        ? widget.status as InterpreterListening
        : null;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: const BoxDecoration(
        color: KottoColors.surface,
        border: Border(top: BorderSide(color: KottoColors.border)),
      ),
      child: widget.textMode
          ? _buildTextComposer(context)
          : _buildDualVoiceControls(context, listening),
    );
  }

  Widget _buildDualVoiceControls(
    BuildContext context,
    InterpreterListening? listening,
  ) {
    final isListeningEn =
        listening != null && widget.direction == TranslationDirection.enToJa;
    final isListeningJa =
        listening != null && widget.direction == TranslationDirection.jaToEn;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Quiet utility row: Continuous loop, Auto Voice, Type
        Row(
          children: [
            Expanded(
              child: _DockUtilityPill(
                icon: LucideIcons.repeat,
                label: widget.continuousMode ? 'Continuous On' : 'Continuous',
                active: widget.continuousMode,
                onTap: () {
                  HapticFeedback.selectionClick();
                  widget.onToggleContinuous();
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _DockUtilityPill(
                icon:
                    widget.autoSpeak ? LucideIcons.volume2 : LucideIcons.volumeX,
                label: widget.autoSpeak ? 'Auto Voice' : 'Muted',
                active: widget.autoSpeak,
                onTap: () {
                  HapticFeedback.selectionClick();
                  widget.onToggleAutoSpeak();
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _DockUtilityPill(
                icon: LucideIcons.keyboard,
                label: 'Type',
                active: false,
                onTap: () {
                  HapticFeedback.selectionClick();
                  widget.onToggleTextMode(true);
                },
              ),
            ),
          ],
        ),
        if (listening != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: _AcousticWaveform(level: listening.soundLevel),
          ),
        const SizedBox(height: 10),
        // Dual 1-tap speaker buttons: You (EN -> JP) & Them (JP -> EN)
        Row(
          children: [
            Expanded(
              child: _SpeakerMicButton(
                primary: true,
                isListening: isListeningEn,
                label: isListeningEn ? 'Stop EN' : 'You · EN',
                sublabel: '→ Polite JP',
                onTap: () {
                  HapticFeedback.mediumImpact();
                  widget.onSpeakAs(TranslationDirection.enToJa);
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _SpeakerMicButton(
                primary: false,
                isListening: isListeningJa,
                label: isListeningJa ? 'Stop JP' : 'Them · JP',
                sublabel: '→ English',
                onTap: () {
                  HapticFeedback.mediumImpact();
                  widget.onSpeakAs(TranslationDirection.jaToEn);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTextComposer(BuildContext context) {
    final hint = widget.direction == TranslationDirection.enToJa
        ? 'Type English to translate...'
        : 'Type Japanese or Romaji (e.g. eki wa doko)...';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        IconButton(
          tooltip: 'Switch to voice mic',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: () {
            HapticFeedback.selectionClick();
            _focusNode.unfocus();
            widget.onToggleTextMode(false);
          },
          icon: const Icon(
            LucideIcons.mic,
            size: 20,
            color: KottoColors.cobalt,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: TextField(
            controller: _textController,
            focusNode: _focusNode,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _handleSend(),
            decoration: InputDecoration(hintText: hint),
          ),
        ),
        const SizedBox(width: 8),
        Semantics(
          button: true,
          label: 'Translate text',
          child: Material(
            color: KottoColors.cobalt,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: _handleSend,
              child: const SizedBox(
                width: 48,
                height: 48,
                child: Icon(
                  LucideIcons.arrowUp,
                  size: 20,
                  color: KottoColors.canvas,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SpeakerMicButton extends StatelessWidget {
  const _SpeakerMicButton({
    required this.primary,
    required this.isListening,
    required this.label,
    required this.sublabel,
    required this.onTap,
  });

  final bool primary;
  final bool isListening;
  final String label;
  final String sublabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fill = isListening
        ? KottoColors.cobaltDeep
        : (primary ? KottoColors.cobalt : KottoColors.surfaceTinted);
    final fg = (primary || isListening)
        ? KottoColors.canvas
        : KottoColors.cobalt;
    final subFg = (primary || isListening)
        ? KottoColors.canvas.withValues(alpha: 0.78)
        : KottoColors.inkSecondary;

    return Semantics(
      button: true,
      label: '$label $sublabel',
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: AnimatedContainer(
            duration: KottoMotion.tactile,
            curve: KottoMotion.spring,
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isListening
                    ? KottoColors.cobaltSoft
                    : (primary ? KottoColors.cobalt : KottoColors.cobaltSoft),
                width: isListening ? 2 : 1,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  isListening ? LucideIcons.square : LucideIcons.mic,
                  size: 18,
                  color: fg,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: fg,
                        ),
                      ),
                      Text(
                        sublabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: subFg,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DockUtilityPill extends StatelessWidget {
  const _DockUtilityPill({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? KottoColors.surfaceTinted : KottoColors.canvas,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 38),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: active ? KottoColors.cobaltSoft : KottoColors.border,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14,
                color: active ? KottoColors.cobalt : KottoColors.inkSecondary,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color:
                        active ? KottoColors.cobalt : KottoColors.inkSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AcousticWaveform extends StatelessWidget {
  const _AcousticWaveform({required this.level});

  final double level;

  @override
  Widget build(BuildContext context) {
    const multipliers = [0.45, 0.78, 1.0, 0.72, 0.42];
    final clamped = level.clamp(0.12, 1.0);

    return SizedBox(
      height: 22,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: multipliers.map((factor) {
          final h = (6 + 16 * clamped * factor).clamp(6.0, 22.0);
          return AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            curve: KottoMotion.spring,
            width: 4,
            height: h,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              color: KottoColors.cobalt,
              borderRadius: BorderRadius.circular(4),
            ),
          );
        }).toList(),
      ),
    );
  }
}
