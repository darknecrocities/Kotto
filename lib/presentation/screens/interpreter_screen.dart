import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/kotto_theme.dart';
import '../../domain/models/translation_models.dart';
import '../controllers/interpreter_controller.dart';
import '../widgets/history_saved_sheet.dart';
import '../widgets/language_politeness_bar.dart';
import '../widgets/live_voice_dock.dart';
import '../widgets/offline_status_sheet.dart';
import '../widgets/read_aloud_output_view.dart';

/// Adaptive single-canvas live offline interpreter screen.
/// Adapts smoothly across Compact (<600dp), Medium (600-839dp), and Expanded (>=840dp).
class InterpreterScreen extends StatelessWidget {
  const InterpreterScreen({
    super.key,
    required this.controller,
  });

  final InterpreterController controller;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: KottoColors.surface,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final width = MediaQuery.sizeOf(context).width;
          final isExpanded = width >= 840;

          return Scaffold(
            backgroundColor: KottoColors.canvas,
            body: SafeArea(
              bottom: false,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (isExpanded) {
                    return Row(
                      children: [
                        Expanded(
                          flex: 7,
                          child: _buildMainColumn(context, maxContentWidth: 680),
                        ),
                        const VerticalDivider(width: 1),
                        SizedBox(
                          width: 340,
                          child: _ExpandedSavedRail(controller: controller),
                        ),
                      ],
                    );
                  }
                  return _buildMainColumn(context, maxContentWidth: 640);
                },
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMainColumn(
    BuildContext context, {
    required double maxContentWidth,
  }) {
    final status = controller.status;
    final engine = controller.engineStatus;

    return Column(
      children: [
        // Top minimal brand header
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxContentWidth),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
              child: Row(
                children: [
                  SvgPicture.asset(
                    'assets/brand/kotto_mark.svg',
                    width: 24,
                    height: 24,
                    semanticsLabel: 'Kotto',
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Row(
                      children: [
                        const Flexible(
                          child: Text(
                            'Kotto',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                              color: KottoColors.inkPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () => _openOfflineStatusSheet(context),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: KottoColors.surfaceTinted,
                                borderRadius: BorderRadius.circular(20),
                                border:
                                    Border.all(color: KottoColors.cobaltSoft),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: const BoxDecoration(
                                      color: KottoColors.cobalt,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      engine.kokoroVoiceReady
                                          ? 'Local'
                                          : 'Offline',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: KottoColors.cobalt,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Local engines',
                    constraints:
                        const BoxConstraints(minWidth: 48, minHeight: 48),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      _openOfflineStatusSheet(context);
                    },
                    icon: const Icon(
                      LucideIcons.cpu,
                      size: 20,
                      color: KottoColors.inkSecondary,
                    ),
                  ),
                  IconButton(
                    tooltip: 'History and saved phrases',
                    constraints:
                        const BoxConstraints(minWidth: 48, minHeight: 48),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      _openHistorySheet(context);
                    },
                    icon: const Icon(
                      LucideIcons.history,
                      size: 20,
                      color: KottoColors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // Scrollable translation canvas (respects 200% font scaling cleanly)
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxContentWidth),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LanguagePolitenessBar(
                      direction: controller.direction,
                      politenessLevel: controller.politenessLevel,
                      onSwapDirection: controller.toggleDirection,
                      onPolitenessChanged: controller.setPolitenessLevel,
                    ),
                    if (status is InterpreterError) ...[
                      const SizedBox(height: 12),
                      _ErrorBanner(
                        message: status.message,
                        onDismiss: controller.dismissError,
                      ),
                    ],
                    const SizedBox(height: 18),
                    ReadAloudOutputView(
                      direction: controller.direction,
                      politenessLevel: controller.politenessLevel,
                      status: status,
                      result: controller.currentResult,
                      isSaved: controller.isCurrentSaved,
                      voiceLabel: engine.activeVoiceLabel,
                      onStarterSelected: controller.translateText,
                      onPlayNormal: () => controller.speakCurrent(speed: 1.0),
                      onPlaySlow: () => controller.speakCurrent(speed: 0.75),
                      onStopSpeaking: controller.stopSpeaking,
                      onToggleSave: controller.toggleSaveCurrent,
                      onClear: controller.clearCanvas,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Ergonomic bottom thumb-arc dual-speaker live voice & text dock
        SafeArea(
          top: false,
          child: LiveVoiceDock(
            direction: controller.direction,
            status: status,
            autoSpeak: controller.autoSpeak,
            continuousMode: controller.continuousMode,
            textMode: controller.textMode,
            onSpeakAs: controller.speakAs,
            onToggleAutoSpeak: controller.toggleAutoSpeak,
            onToggleContinuous: controller.toggleContinuousMode,
            onToggleTextMode: controller.setTextMode,
            onSubmitText: controller.translateText,
          ),
        ),
      ],
    );
  }

  void _openHistorySheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: KottoColors.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.82,
      ),
      builder: (_) => HistorySavedSheet(
        controller: controller,
        onSelectItem: controller.restoreHistoryItem,
      ),
    );
  }

  void _openOfflineStatusSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: KottoColors.canvas,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => OfflineStatusSheet(controller: controller),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({
    required this.message,
    required this.onDismiss,
  });

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: KottoColors.errorSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: KottoColors.errorInk.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            LucideIcons.circleAlert,
            size: 18,
            color: KottoColors.errorInk,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 13,
                color: KottoColors.errorInk,
                height: 1.4,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Dismiss notice',
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            onPressed: onDismiss,
            icon: const Icon(
              LucideIcons.x,
              size: 16,
              color: KottoColors.errorInk,
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpandedSavedRail extends StatelessWidget {
  const _ExpandedSavedRail({required this.controller});

  final InterpreterController controller;

  @override
  Widget build(BuildContext context) {
    final items = controller.recentHistory;
    return Container(
      color: KottoColors.surface,
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'RECENT LOCAL PHRASES',
            style: Theme.of(context).textTheme.labelSmall,
          ),
          const SizedBox(height: 12),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text(
                      'No local history yet.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  )
                : ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const Divider(height: 16),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => controller.restoreHistoryItem(item),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.romajiText ?? item.outputText,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              if (item.hiraganaText != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                  item.hiraganaText!,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: KottoColors.cobalt,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 2),
                              Text(
                                item.sourceText,
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
