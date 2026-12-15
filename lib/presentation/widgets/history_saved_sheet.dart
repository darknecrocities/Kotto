import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/kotto_theme.dart';
import '../../domain/models/translation_models.dart';
import '../controllers/interpreter_controller.dart';

/// Slide-up local SQLite History & Saved Phrases sheet.
class HistorySavedSheet extends StatefulWidget {
  const HistorySavedSheet({
    super.key,
    required this.controller,
    required this.onSelectItem,
  });

  final InterpreterController controller;
  final ValueChanged<TranslationHistoryItem> onSelectItem;

  @override
  State<HistorySavedSheet> createState() => _HistorySavedSheetState();
}

class _HistorySavedSheetState extends State<HistorySavedSheet> {
  bool _showSavedOnly = false;
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final items = _showSavedOnly
            ? widget.controller.savedPhrases
            : widget.controller.recentHistory;

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
                      'Local Phrasebook',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Close phrasebook',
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
                const SizedBox(height: 12),
                _buildTabToggle(),
                const SizedBox(height: 12),
                TextField(
                  controller: _searchController,
                  onChanged: widget.controller.searchHistory,
                  decoration: const InputDecoration(
                    hintText: 'Search Romaji, Hiragana, or English...',
                    prefixIcon: Icon(
                      LucideIcons.search,
                      size: 18,
                      color: KottoColors.inkMuted,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Flexible(
                  child: items.isEmpty
                      ? _buildEmptyState(context)
                      : ListView.separated(
                          shrinkWrap: true,
                          itemCount: items.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) =>
                              _buildItemRow(context, items[index]),
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTabToggle() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: KottoColors.surfaceTinted,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: KottoColors.border),
      ),
      child: Row(
        children: [
          _tabChip('Recent', !_showSavedOnly, () {
            setState(() => _showSavedOnly = false);
          }),
          _tabChip('Saved', _showSavedOnly, () {
            setState(() => _showSavedOnly = true);
          }),
        ],
      ),
    );
  }

  Widget _tabChip(String label, bool active, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: KottoMotion.tactile,
          curve: KottoMotion.spring,
          constraints: const BoxConstraints(minHeight: 40),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? KottoColors.cobalt : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: active ? KottoColors.canvas : KottoColors.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            LucideIcons.bookmark,
            size: 28,
            color: KottoColors.inkMuted,
          ),
          const SizedBox(height: 12),
          Text(
            _showSavedOnly
                ? 'No saved phrases yet'
                : 'No local translations yet',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: KottoColors.inkSecondary,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            _showSavedOnly
                ? 'Bookmark any polite phrase to keep it ready offline.'
                : 'Your translations are stored strictly on this device.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }

  Widget _buildItemRow(BuildContext context, TranslationHistoryItem item) {
    final primaryLine =
        item.romajiText != null && item.romajiText!.isNotEmpty
            ? item.romajiText!
            : item.outputText;
    final secondaryLine =
        item.hiraganaText != null && item.hiraganaText!.isNotEmpty
            ? item.hiraganaText!
            : item.sourceText;

    return Material(
      color: KottoColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onSelectItem(item);
          Navigator.of(context).pop();
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: KottoColors.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.sourceText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: KottoColors.inkMuted,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      primaryLine,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      secondaryLine,
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: KottoColors.cobalt,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: item.isSaved ? 'Unsave phrase' : 'Save phrase',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  widget.controller.toggleHistoryItemSaved(item);
                },
                icon: Icon(
                  LucideIcons.bookmark,
                  size: 18,
                  color:
                      item.isSaved ? KottoColors.cobalt : KottoColors.inkMuted,
                ),
              ),
              IconButton(
                tooltip: 'Delete entry',
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  widget.controller.deleteHistoryItem(item);
                },
                icon: const Icon(
                  LucideIcons.trash2,
                  size: 17,
                  color: KottoColors.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
