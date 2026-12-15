import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/kotto_theme.dart';
import '../../domain/models/translation_models.dart';

/// Ergonomic bottom thumb-arc dock with tactile live voice mic,
/// 5-bar cobalt acoustic waveform, auto-speak toggle, and inline text composer.
class LiveVoiceDock extends StatefulWidget {
  const LiveVoiceDock({
    super.key,
    required this.direction,
    required this.status,
    required this.autoSpeak,
    required this.textMode,
    required this.onMicTap,
    required this.onToggleAutoSpeak,
    required this.onToggleTextMode,
    required this.onSubmitText,
  });

  final TranslationDirection direction;
  final InterpreterStatus status;
  final bool autoSpeak;
  final bool textMode;
  final VoidCallback onMicTap;
  final VoidCallback onToggleAutoSpeak;
  final ValueChanged<bool> onToggleTextMode;
  final ValueChanged<String> onSubmitText;

  @override
  State<LiveVoiceDock> createState() => _LiveVoiceDockState();
}

class _LiveVoiceDockState extends State<LiveVoiceDock> {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _micPressed = false;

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
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: const BoxDecoration(
        color: KottoColors.surface,
        border: Border(top: BorderSide(color: KottoColors.border)),
      ),
      child: widget.textMode
          ? _buildTextComposer(context)
          : _buildVoiceControls(context, listening),
    );
  }

  Widget _buildVoiceControls(
    BuildContext context,
    InterpreterListening? listening,
  ) {
    final isListening = listening != null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isListening)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _AcousticWaveform(level: listening.soundLevel),
          ),
        Row(
          children: [
            Expanded(
              child: Center(
                child: _DockSideButton(
                  icon: widget.autoSpeak
                      ? LucideIcons.volume2
                      : LucideIcons.volumeX,
                  label: widget.autoSpeak ? 'Auto Voice' : 'Muted',
                  active: widget.autoSpeak,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.onToggleAutoSpeak();
                  },
                ),
              ),
            ),
            const SizedBox(width: 8),
            Semantics(
              button: true,
              label: isListening
                  ? 'Stop listening'
                  : 'Speak ${widget.direction.sourceLabel}',
              child: GestureDetector(
                onTapDown: (_) => setState(() => _micPressed = true),
                onTapCancel: () => setState(() => _micPressed = false),
                onTapUp: (_) => setState(() => _micPressed = false),
                onTap: () {
                  HapticFeedback.mediumImpact();
                  widget.onMicTap();
                },
                child: AnimatedScale(
                  scale: _micPressed ? 0.94 : 1.0,
                  duration: KottoMotion.tactile,
                  curve: KottoMotion.spring,
                  child: AnimatedContainer(
                    duration: KottoMotion.tactile,
                    curve: KottoMotion.spring,
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: isListening
                          ? KottoColors.cobaltDeep
                          : KottoColors.cobalt,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isListening
                            ? KottoColors.cobaltSoft
                            : KottoColors.cobalt,
                        width: isListening ? 4 : 1,
                      ),
                    ),
                    child: Icon(
                      isListening ? LucideIcons.square : LucideIcons.mic,
                      color: KottoColors.canvas,
                      size: isListening ? 22 : 26,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Center(
                child: _DockSideButton(
                  icon: LucideIcons.keyboard,
                  label: 'Type',
                  active: false,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    widget.onToggleTextMode(true);
                  },
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTextComposer(BuildContext context) {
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
            decoration: InputDecoration(
              hintText: 'Type ${widget.direction.sourceLabel} to translate...',
            ),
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

class _DockSideButton extends StatelessWidget {
  const _DockSideButton({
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
      color: active ? KottoColors.surfaceTinted : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 64, minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 19,
                color: active ? KottoColors.cobalt : KottoColors.inkSecondary,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: active ? KottoColors.cobalt : KottoColors.inkSecondary,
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
      height: 24,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: multipliers.map((factor) {
          final h = (6 + 18 * clamped * factor).clamp(6.0, 24.0);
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
