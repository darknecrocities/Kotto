import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/kotto_theme.dart';
import '../controllers/interpreter_controller.dart';

/// Transparent on-device status inspector for Kotto's fully local engines.
class OfflineStatusSheet extends StatelessWidget {
  const OfflineStatusSheet({
    super.key,
    required this.controller,
  });

  final InterpreterController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final status = controller.engineStatus;

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: KottoColors.borderStrong,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Text(
                      'Local Engines',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Close local engines',
                      constraints:
                          const BoxConstraints(minWidth: 44, minHeight: 44),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(
                        LucideIcons.x,
                        size: 20,
                        color: KottoColors.inkSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Kotto runs strictly on-device with zero cloud translation or cloud voice APIs.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),
                _EngineRow(
                  icon: LucideIcons.mic,
                  title: 'SenseVoice-Small INT8 ASR',
                  subtitle: 'Fast offline Japanese, English & code-switch STT',
                  ready: status.onDeviceSpeechReady,
                  pendingLabel: 'Warming',
                ),
                const SizedBox(height: 8),
                _EngineRow(
                  icon: LucideIcons.sparkles,
                  title: 'Qwen2.5-1.5B Local LLM',
                  subtitle: status.localLlmReady
                      ? 'Active on-device (Vulkan GPU / NEON)'
                      : status.localLlmDownloading
                          ? 'Downloading ${(status.localLlmDownloadProgress * 100).round()}% (~986 MB)...'
                          : 'Optional high-accuracy local translator (~986 MB)',
                  ready: status.localLlmReady,
                  pendingLabel:
                      status.localLlmDownloading ? 'Downloading' : 'Optional',
                ),
                if (!status.localLlmReady) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: KottoColors.cobalt,
                      side: const BorderSide(color: KottoColors.cobaltSoft),
                      minimumSize: const Size.fromHeight(44),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: status.localLlmDownloading
                        ? null
                        : () async {
                            HapticFeedback.selectionClick();
                            await controller.downloadLocalLlmPack();
                          },
                    icon: status.localLlmDownloading
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(LucideIcons.download, size: 16),
                    label: Text(
                      status.localLlmDownloading
                          ? 'Downloading Qwen2.5-1.5B (${(status.localLlmDownloadProgress * 100).round()}%)...'
                          : 'Download High-Accuracy Local LLM (~986 MB)',
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                _VoiceSpeedToggle(
                  fastMode: status.fastVoiceMode,
                  kokoroReady: status.kokoroVoiceReady,
                  onChanged: (fast) {
                    HapticFeedback.selectionClick();
                    controller.setFastVoiceMode(fast);
                  },
                ),
                const SizedBox(height: 8),
                _EngineRow(
                  icon: LucideIcons.audioLines,
                  title: 'Japanese Male Voice',
                  subtitle: status.activeVoiceLabel,
                  ready: status.fastVoiceMode || status.kokoroVoiceReady,
                  pendingLabel:
                      status.kokoroExtracting ? 'Preparing' : 'Ready',
                ),
                const SizedBox(height: 8),
                _EngineRow(
                  icon: LucideIcons.languages,
                  title: 'Kuromoji Reading Engine',
                  subtitle: 'Offline Kanji -> Hiragana & Romaji',
                  ready: status.kuromojiReady,
                ),
                const SizedBox(height: 8),
                _EngineRow(
                  icon: LucideIcons.bookOpen,
                  title: 'Bundled Polite Lexicon',
                  subtitle:
                      '${status.lexiconPhraseCount} curated Polite & Keigo templates',
                  ready: status.lexiconPhraseCount > 0,
                ),
                const SizedBox(height: 8),
                _EngineRow(
                  icon: LucideIcons.cpu,
                  title: 'ML Kit Open-Vocabulary Pack',
                  subtitle: status.mlKitModelCached
                      ? 'Cached locally on device (~30 MB)'
                      : 'Optional one-time local cache for freeform sentences',
                  ready: status.mlKitModelCached,
                  pendingLabel: 'Not cached',
                ),
                if (!status.mlKitModelCached) ...[
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: KottoColors.cobalt,
                      foregroundColor: KottoColors.canvas,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: controller.syncingMlKit
                        ? null
                        : () async {
                            HapticFeedback.selectionClick();
                            await controller.syncMlKitPackLocally();
                          },
                    icon: controller.syncingMlKit
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: KottoColors.canvas,
                            ),
                          )
                        : const Icon(LucideIcons.download, size: 18),
                    label: Text(
                      controller.syncingMlKit
                          ? 'Caching on-device pack...'
                          : 'Cache Open-Vocab Pack Locally (~30 MB)',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        );
      },
    );
  }
}

class _VoiceSpeedToggle extends StatelessWidget {
  const _VoiceSpeedToggle({
    required this.fastMode,
    required this.kokoroReady,
    required this.onChanged,
  });

  final bool fastMode;
  final bool kokoroReady;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: KottoColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: KottoColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: _VoiceModePill(
              label: 'Instant Male (~0.3s)',
              selected: fastMode,
              onTap: () => onChanged(true),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _VoiceModePill(
              label: kokoroReady ? 'Kokoro Studio' : 'Kokoro (Warming)',
              selected: !fastMode,
              onTap: () => onChanged(false),
            ),
          ),
        ],
      ),
    );
  }
}

class _VoiceModePill extends StatelessWidget {
  const _VoiceModePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? KottoColors.cobalt : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          height: 40,
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? KottoColors.canvas : KottoColors.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _EngineRow extends StatelessWidget {
  const _EngineRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.ready,
    this.pendingLabel = 'Loading',
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool ready;
  final String pendingLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: KottoColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: KottoColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: KottoColors.surfaceTinted,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: KottoColors.cobalt),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontSize: 14.5,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontSize: 12.5,
                      ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: ready ? KottoColors.surfaceTinted : KottoColors.canvas,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: ready ? KottoColors.cobaltSoft : KottoColors.border,
              ),
            ),
            child: Text(
              ready ? 'Ready' : pendingLabel,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: ready ? KottoColors.cobalt : KottoColors.inkMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
