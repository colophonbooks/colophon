import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/book_repository.dart';
import '../l10n/app_localizations.dart';
import '../l10n/labels.dart';
import '../services/daily_passage.dart';
import '../state/library_controller.dart';
import '../state/settings_controller.dart';
import 'common.dart';

/// 書籍一覧の上に出す「今日の一節」（お気に入りのノートから毎日1件）。
/// 設定で無効のとき、今日は閉じたとき、お気に入りのノートがないときは何も出さない。
class DailyPassageCard extends StatefulWidget {
  const DailyPassageCard({super.key, required this.onOpenBook});

  final ValueChanged<int> onOpenBook;

  @override
  State<DailyPassageCard> createState() => _DailyPassageCardState();
}

class _DailyPassageCardState extends State<DailyPassageCard> {
  /// 「ほかの一節」を押した回数と、その日付（日付が変わったら数え直す）。
  int _skip = 0;
  var _skipDay = dailyPassageToday();

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    // 書籍の保存・お気に入りの切り替え・同期のたびに一覧が読み直されるので、そのとき候補も読み直す
    context.watch<LibraryController>();
    final today = dailyPassageToday();
    if (!settings.dailyPassage || settings.dailyPassageHiddenOn == today) return const SizedBox.shrink();
    if (_skipDay != today) {
      _skipDay = today;
      _skip = 0;
    }
    final candidates = context.read<BookRepository>().favoriteNotes();
    final passage = pickDailyPassage(candidates, today, skip: _skip);
    if (passage == null) return const SizedBox.shrink();

    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final note = passage.note;
    final detail = [
      if (note.category != null) l.category(note.category),
      if (note.page != null) 'p.${note.page}',
    ].join('  ·  ');
    return ContentWidth(
      maxWidth: 960,
      child: Card(
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        // 一覧の背景に埋もれないよう、地を一段濃くし、左端に栞の紐のような帯を付ける
        color: theme.colorScheme.surfaceContainerHigh,
        clipBehavior: Clip.antiAlias,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: theme.colorScheme.primary, width: 4)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.format_quote, size: 18, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l.dailyPassageTitle,
                        style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary),
                      ),
                    ),
                    IconButton(
                      tooltip: l.dailyPassageHide,
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => settings.hideDailyPassage(today),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(note.body, maxLines: 4, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyLarge),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: passage.title, style: theme.textTheme.titleSmall),
                      if (passage.author != null) TextSpan(text: '  ${passage.author}', style: theme.textTheme.bodySmall),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (detail.isNotEmpty) Text(detail, style: theme.textTheme.labelSmall),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (candidates.length > 1)
                      TextButton.icon(
                        icon: const Icon(Icons.shuffle, size: 18),
                        label: Text(l.dailyPassageNext),
                        onPressed: () => setState(() => _skip++),
                      ),
                    TextButton.icon(
                      icon: const Icon(Icons.menu_book_outlined, size: 18),
                      label: Text(l.dailyPassageOpenBook),
                      onPressed: () => widget.onOpenBook(passage.bookId),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
