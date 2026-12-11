import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/book_repository.dart';
import '../l10n/app_localizations.dart';
import '../models/book.dart';
import '../state/library_controller.dart';
import '../state/settings_controller.dart';
import 'book_edit_screen.dart';
import 'book_selection.dart';
import 'common.dart';
import 'daily_passage_card.dart';
import 'data_transfer.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'tag_manager_screen.dart';

enum _MenuAction { tags, export, import, settings }

class BookListScreen extends StatefulWidget {
  const BookListScreen({super.key});

  @override
  State<BookListScreen> createState() => _BookListScreenState();
}

class _BookListScreenState extends State<BookListScreen> {
  final _selection = BookSelection();

  @override
  void initState() {
    super.initState();
    _selection.addListener(_onSelectionChanged);
  }

  @override
  void dispose() {
    _selection.removeListener(_onSelectionChanged);
    _selection.dispose();
    super.dispose();
  }

  void _onSelectionChanged() => setState(() {});

  Future<void> _editTags(List<int> order) async {
    final ids = _selection.selectedIn(order);
    if (ids.isEmpty) return;
    final changed = await runBulkTagEdit(context, ids);
    if (changed && mounted) _selection.clear();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final settings = context.watch<SettingsController>();
    final books = context.watch<LibraryController>().books;
    final order = [for (final b in books) b.id];
    if (_selection.active) {
      // 同期などで一覧から消えた書籍を選択から外す（build 中は通知できないため描画後に行う）
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _selection.retain(order);
      });
    }

    return Scaffold(
      appBar: _selection.active
          ? selectionAppBar(context, selection: _selection, order: order, onEditTags: () => _editTags(order))
          : AppBar(
            title: Text(l.appTitle),
            actions: [
              IconButton(
                tooltip: l.searchTooltip,
                icon: const Icon(Icons.search),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const SearchScreen()),
                ),
              ),
              IconButton(
                tooltip: settings.gridView ? l.showAsListTooltip : l.showAsGridTooltip,
                icon: Icon(settings.gridView ? Icons.view_list_outlined : Icons.grid_view_outlined),
                onPressed: () => settings.setGridView(!settings.gridView),
              ),
              PopupMenuButton<BookSort>(
                tooltip: l.sortTooltip,
                icon: const Icon(Icons.sort),
                initialValue: settings.sort,
                onSelected: (sort) {
                  settings.setSort(sort);
                  context.read<LibraryController>().sort = sort;
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: BookSort.recent, child: Text(l.sortRecent)),
                  PopupMenuItem(value: BookSort.title, child: Text(l.sortTitle)),
                  PopupMenuItem(value: BookSort.statusAscending, child: Text(l.sortStatusAscending)),
                  PopupMenuItem(value: BookSort.statusDescending, child: Text(l.sortStatusDescending)),
                ],
              ),
              PopupMenuButton<_MenuAction>(
                onSelected: (action) => switch (action) {
                  _MenuAction.tags => Navigator.push(
                      context,
                      MaterialPageRoute<void>(builder: (_) => const TagManagerScreen()),
                    ),
                  _MenuAction.export => runExport(context),
                  _MenuAction.import => runImport(context),
                  _MenuAction.settings => Navigator.push(
                      context,
                      MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
                    ),
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: _MenuAction.tags, child: Text(l.menuTags)),
                  PopupMenuItem(value: _MenuAction.export, child: Text(l.menuExport)),
                  PopupMenuItem(value: _MenuAction.import, child: Text(l.menuImport)),
                  PopupMenuItem(value: _MenuAction.settings, child: Text(l.menuSettings)),
                ],
              ),
            ],
          ),
      body: SelectionScope(
        selection: _selection,
        order: order,
        child: ScreenBody(
          child: Column(
            children: [
              DailyPassageCard(onOpenBook: (id) => openBookEditor(context, bookId: id)),
              Expanded(
                child: books.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(l.emptyLibrary, textAlign: TextAlign.center),
                        ),
                      )
                    : settings.gridView
                        ? _BookGrid(books: books, selection: _selection)
                        : _BookList(books: books, selection: _selection),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: _selection.active
          ? null
          : FloatingActionButton.extended(
              icon: const Icon(Icons.add),
              label: Text(l.addBook),
              onPressed: () => openBookEditor(context),
            ),
    );
  }
}

Future<void> openBookEditor(BuildContext context, {int? bookId}) => Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => BookEditScreen(bookId: bookId)),
    );

/// 書籍を押したとき: 選択モード中や修飾キー付きなら選択を切り替え、そうでなければ本を開く。
void _tapBook(BuildContext context, BookSelection selection, List<BookSummary> books, int id) {
  if (!selection.handleTap(id, [for (final b in books) b.id])) openBookEditor(context, bookId: id);
}

class _BookList extends StatelessWidget {
  const _BookList({required this.books, required this.selection});

  final List<BookSummary> books;
  final BookSelection selection;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 88),
      itemCount: books.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, i) {
        final b = books[i];
        final subtitle = [
          if (b.author != null) b.author!,
          if (b.tags.isNotEmpty) b.tags.map((t) => '#$t').join(' '),
        ];
        final selected = selection.contains(b.id);
        final cover = CoverThumbnail(bytes: b.thumbnail, title: b.title, width: 36, height: 52);
        return ContentWidth(
          maxWidth: 960,
          // ListTile は右クリックを受け取れないため外側で受ける
          child: GestureDetector(
            onSecondaryTap: () => selection.startOrToggle(b.id),
            child: ListTile(
              selected: selected,
              selectedTileColor: scheme.secondaryContainer,
              leading: selection.active
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [SelectionMark(selected: selected), const SizedBox(width: 8), cover],
                    )
                  : cover,
              title: Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: subtitle.isEmpty
                  ? null
                  : Text(subtitle.join('  ·  '), maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  StatusBadge(status: b.status, progress: b.progress),
                  if (b.readCount >= 2) ...[
                    const SizedBox(height: 4),
                    Text(l.readCount(b.readCount), style: textTheme.labelSmall),
                  ],
                ],
              ),
              onTap: () => _tapBook(context, selection, books, b.id),
              onLongPress: () => selection.startOrToggle(b.id),
            ),
          ),
        );
      },
    );
  }
}

class _BookGrid extends StatelessWidget {
  const _BookGrid({required this.books, required this.selection});

  final List<BookSummary> books;
  final BookSelection selection;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 170,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 0.52,
      ),
      itemCount: books.length,
      itemBuilder: (context, i) {
        final b = books[i];
        final selected = selection.contains(b.id);
        return InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _tapBook(context, selection, books, b.id),
          onLongPress: () => selection.startOrToggle(b.id),
          onSecondaryTap: () => selection.startOrToggle(b.id),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Material(
                      elevation: 2,
                      borderRadius: BorderRadius.circular(6),
                      child: CoverThumbnail(
                        bytes: b.thumbnail,
                        title: b.title,
                        width: double.infinity,
                        height: double.infinity,
                      ),
                    ),
                    if (selected)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: scheme.primary, width: 3),
                          color: scheme.primary.withValues(alpha: 0.12),
                        ),
                      ),
                    if (selection.active)
                      Align(alignment: Alignment.topLeft, child: SelectionMark(selected: selected)),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: textTheme.bodySmall),
              const SizedBox(height: 4),
              Wrap(
                spacing: 4,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusBadge(status: b.status, progress: b.progress),
                  if (b.readCount >= 2) Text(l.readCount(b.readCount), style: textTheme.labelSmall),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
