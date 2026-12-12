import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../l10n/labels.dart';
import '../models/book.dart';
import '../services/backup.dart';
import 'common.dart';

/// 1冊分のノートを、分類と★で選んでテキストファイルに書き出す。
Future<void> runNoteExport(BuildContext context, Book book) async {
  final l = AppLocalizations.of(context);
  if (book.notes.isEmpty) {
    showMessage(context, l.exportNotesEmpty);
    return;
  }
  final notes = await showDialog<List<Note>>(
    context: context,
    builder: (context) => _NoteExportDialog(notes: book.notes),
  );
  if (notes == null || !context.mounted) return;

  try {
    final stem = fileNameStem(book.title);
    final saved = await FilePicker.saveFile(
      dialogTitle: l.exportNotes,
      fileName: stem.isEmpty ? '${l.notesSection}.txt' : '${stem}_${l.notesSection}.txt',
      bytes: utf8.encode(exportNotesText(book, notes, l)),
      mimeType: 'text/plain',
      type: FileType.custom,
      allowedExtensions: ['txt'],
    );
    if (saved != null && context.mounted) showMessage(context, l.exportDone);
  } catch (_) {
    if (context.mounted) showMessage(context, l.exportFailed);
  }
}

/// 書き出すノートを選ぶダイアログ。分類（複数選択）と「★付きだけ」の両方に当てはまるノートを返す。
class _NoteExportDialog extends StatefulWidget {
  const _NoteExportDialog({required this.notes});

  final List<Note> notes;

  @override
  State<_NoteExportDialog> createState() => _NoteExportDialogState();
}

class _NoteExportDialogState extends State<_NoteExportDialog> {
  /// 分類の並び（分類なしは最後）。
  static const _categories = <NoteCategory?>[...NoteCategory.values, null];

  late final Set<NoteCategory?> _selected = {for (final n in widget.notes) n.category};
  bool _favoritesOnly = false;

  List<Note> get _chosen => [
        for (final n in widget.notes)
          if (_selected.contains(n.category) && (!_favoritesOnly || n.favorite)) n,
      ];

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final chosen = _chosen;
    final hasFavorites = widget.notes.any((n) => n.favorite);
    final counts = {for (final c in _categories) c: widget.notes.where((n) => n.category == c).length};
    return AlertDialog(
      title: Text(l.exportNotes),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final c in _categories)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                dense: true,
                title: Text('${l.category(c)} (${counts[c]})'),
                value: _selected.contains(c),
                // ノートのない分類は選んでも何も出ないため、押せなくする
                onChanged: counts[c] == 0
                    ? null
                    : (v) => setState(() => v == true ? _selected.add(c) : _selected.remove(c)),
              ),
            const Divider(),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              dense: true,
              title: Text(l.exportNotesFavoritesOnly),
              value: _favoritesOnly,
              onChanged: hasFavorites ? (v) => setState(() => _favoritesOnly = v ?? false) : null,
            ),
            const SizedBox(height: 8),
            Text(l.exportNotesCount(chosen.length), style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(
          onPressed: chosen.isEmpty ? null : () => Navigator.pop(context, chosen),
          child: Text(l.exportNotesAction),
        ),
      ],
    );
  }
}
