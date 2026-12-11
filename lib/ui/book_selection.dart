import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/book_repository.dart';
import '../l10n/app_localizations.dart';
import '../services/bulk_tags.dart';
import '../services/search.dart';
import '../state/library_controller.dart';
import 'common.dart';

/// 書籍一覧・検索結果で、複数の書籍を選ぶ状態。1冊以上選んでいる間を「選択モード」とする。
class BookSelection extends ChangeNotifier {
  final Set<int> _ids = {};

  /// Shift＋クリックで範囲を選ぶときの起点（最後に選択を切り替えた書籍）。
  int? _anchor;

  bool get active => _ids.isNotEmpty;

  bool contains(int id) => _ids.contains(id);

  /// 表示している並び [order] のうち、選んでいる書籍（表示の順）。
  List<int> selectedIn(List<int> order) => [
        for (final id in order)
          if (_ids.contains(id)) id,
      ];

  /// 書籍を押したときの動き。選択に使ったら true、本を開くべきなら false を返す。
  ///
  /// - 選択モード中のクリック、Ctrl（Mac は ⌘）＋クリック: その書籍の選択を切り替える
  /// - Shift＋クリック: 起点からその書籍までを選ぶ
  /// - 選択モードでないときの修飾キーなしのクリック: 選ばない（本を開く）
  bool handleTap(int id, List<int> order) {
    final keys = HardwareKeyboard.instance;
    if (keys.isShiftPressed && _anchor != null && order.contains(_anchor)) {
      selectRange(id, order);
      return true;
    }
    if (active || keys.isControlPressed || keys.isMetaPressed || keys.isShiftPressed) {
      toggle(id);
      return true;
    }
    return false;
  }

  void toggle(int id) {
    if (!_ids.remove(id)) _ids.add(id);
    _anchor = id;
    notifyListeners();
  }

  /// 長押し・右クリック: 選択モードでなければ、その書籍を選んで選択モードに入る。選択モード中は切り替える。
  void startOrToggle(int id) => toggle(id);

  /// 起点から [id] までの書籍を選ぶ（選んでいたものは外さない）。
  void selectRange(int id, List<int> order) {
    final from = order.indexOf(_anchor!);
    final to = order.indexOf(id);
    if (to < 0) return;
    final (start, end) = from <= to ? (from, to) : (to, from);
    _ids.addAll(order.sublist(start, end + 1));
    notifyListeners();
  }

  void selectAll(List<int> order) {
    _ids.addAll(order);
    notifyListeners();
  }

  void clear() {
    if (_ids.isEmpty) return;
    _ids.clear();
    _anchor = null;
    notifyListeners();
  }

  /// 表示から消えた書籍（同期で削除されたなど）を選択から外す。
  void retain(Iterable<int> visible) {
    final keep = visible.toSet();
    final before = _ids.length;
    _ids.removeWhere((id) => !keep.contains(id));
    if (_anchor != null && !keep.contains(_anchor)) _anchor = null;
    if (_ids.length != before) notifyListeners();
  }
}

/// 選択モードのアプリバー（×・選んだ冊数・すべて選択・タグを編集）。
PreferredSizeWidget selectionAppBar(
  BuildContext context, {
  required BookSelection selection,
  required List<int> order,
  required VoidCallback onEditTags,
}) {
  final l = AppLocalizations.of(context);
  final compact = isCompact(context);
  return AppBar(
    leading: IconButton(
      tooltip: l.selectionCancel,
      icon: const Icon(Icons.close),
      onPressed: selection.clear,
    ),
    title: Text(l.selectionCount(selection.selectedIn(order).length)),
    actions: [
      IconButton(
        tooltip: l.selectAll,
        icon: const Icon(Icons.select_all),
        onPressed: () => selection.selectAll(order),
      ),
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: compact
            ? IconButton(tooltip: l.editTags, icon: const Icon(Icons.sell_outlined), onPressed: onEditTags)
            : FilledButton.tonalIcon(
                icon: const Icon(Icons.sell_outlined),
                label: Text(l.editTags),
                onPressed: onEditTags,
              ),
      ),
    ],
  );
}

/// 選択モードのキー操作（Ctrl／⌘＋A ですべて選択、Esc で選択をやめる）と、戻る操作で選択をやめる動き。
class SelectionScope extends StatefulWidget {
  const SelectionScope({super.key, required this.selection, required this.order, required this.child});

  final BookSelection selection;
  final List<int> order;
  final Widget child;

  @override
  State<SelectionScope> createState() => _SelectionScopeState();
}

class _SelectionScopeState extends State<SelectionScope> {
  final _focus = FocusNode(debugLabel: 'SelectionScope');
  bool _wasActive = false;

  @override
  void initState() {
    super.initState();
    widget.selection.addListener(_onSelectionChanged);
  }

  @override
  void didUpdateWidget(SelectionScope old) {
    super.didUpdateWidget(old);
    if (old.selection != widget.selection) {
      old.selection.removeListener(_onSelectionChanged);
      widget.selection.addListener(_onSelectionChanged);
    }
  }

  @override
  void dispose() {
    widget.selection.removeListener(_onSelectionChanged);
    _focus.dispose();
    super.dispose();
  }

  void _onSelectionChanged() {
    final active = widget.selection.active;
    // 選択モードに入ったら Esc・Ctrl＋A を受けられるようフォーカスをここへ移す
    // （検索画面では入力欄が選択モードのアプリバーに置き換わり、フォーカスの行き場がなくなる）
    if (active && !_wasActive && !_focus.hasFocus) _focus.requestFocus();
    _wasActive = active;
  }

  @override
  Widget build(BuildContext context) {
    final selection = widget.selection;
    final active = selection.active;
    return PopScope(
      canPop: !active,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) selection.clear();
      },
      child: CallbackShortcuts(
        bindings: active
            ? {
                const SingleActivator(LogicalKeyboardKey.escape): selection.clear,
                const SingleActivator(LogicalKeyboardKey.keyA, control: true): () => selection.selectAll(widget.order),
                const SingleActivator(LogicalKeyboardKey.keyA, meta: true): () => selection.selectAll(widget.order),
              }
            : const {},
        child: Focus(focusNode: _focus, child: widget.child),
      ),
    );
  }
}

/// 書影の左上に重ねる、選んでいるかどうかの印（選択モード中だけ表示）。
class SelectionMark extends StatelessWidget {
  const SelectionMark({super.key, required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(2),
      child: DecoratedBox(
        decoration: BoxDecoration(shape: BoxShape.circle, color: selected ? scheme.surface : scheme.surface.withValues(alpha: 0.8)),
        child: Icon(
          selected ? Icons.check_circle : Icons.radio_button_unchecked,
          size: 22,
          color: selected ? scheme.primary : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// 選んだ書籍のタグをまとめて付け外しする。変更したら true。
///
/// 変更したあとは、少しのあいだ「元に戻す」を出す。[onChanged] は変更と取り消しのたびに呼ぶ
/// （検索画面が結果を読み直すため）。
Future<bool> runBulkTagEdit(BuildContext context, List<int> bookIds, {VoidCallback? onChanged}) async {
  final l = AppLocalizations.of(context);
  final repo = context.read<BookRepository>();
  final library = context.read<LibraryController>();
  final before = repo.tagsOfBooks(bookIds);
  if (before.isEmpty) return false;
  final edits = await showDialog<Map<String, TagEdit>>(
    context: context,
    builder: (_) => _BulkTagDialog(before: before, allTags: repo.tagNames()),
  );
  if (edits == null || !context.mounted) return false;
  // ダイアログを開いている間に同期で変わっていることがあるため、そのときのタグに当てる
  final current = repo.tagsOfBooks(bookIds);
  final after = applyTagEdits(current, edits);
  if (after.isEmpty) {
    showMessage(context, l.bulkTagsNoChange);
    return false;
  }
  final previous = {for (final id in after.keys) id: current[id]!};
  repo.replaceTags(after);
  library.reload();
  onChanged?.call();
  showMessage(
    context,
    l.bulkTagsDone(after.length),
    actionLabel: l.undo,
    onAction: () {
      // 取り消すまでに、その書籍のタグがほかで変えられていたら、その変更は残す
      final now = repo.tagsOfBooks(previous.keys);
      final restore = {
        for (final MapEntry(key: id, value: tags) in previous.entries)
          if (now[id] case final n? when sameTags(n, after[id]!)) id: tags,
      };
      if (restore.isEmpty) return;
      repo.replaceTags(restore);
      library.reload();
      onChanged?.call();
    },
  );
  return true;
}

class _BulkTagDialog extends StatefulWidget {
  const _BulkTagDialog({required this.before, required this.allTags});

  /// 選んだ書籍の、今のタグ（書籍の id → タグ）。
  final Map<int, List<String>> before;
  final List<String> allTags;

  @override
  State<_BulkTagDialog> createState() => _BulkTagDialogState();
}

class _BulkTagDialogState extends State<_BulkTagDialog> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode();

  /// このダイアログで新しく入力したタグ（一覧の先頭に出す）。
  final List<String> _newTags = [];
  final Map<String, TagEdit> _edits = {};

  /// タグの同一判定キー → そのタグが付いている書籍の数。
  final Map<String, int> _holders = {};

  @override
  void initState() {
    super.initState();
    for (final tags in widget.before.values) {
      for (final key in {for (final t in tags) tagKey(t)}) {
        _holders[key] = (_holders[key] ?? 0) + 1;
      }
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  int get _total => widget.before.length;

  int _count(String tag) => _holders[tagKey(tag)] ?? 0;

  TagEdit _edit(String tag) => _edits[tag] ?? TagEdit.keep;

  /// チェック欄の表示: すべてに付く（true）・どれにも付かない（false）・一部だけ（null）。
  bool? _value(String tag) => switch (_edit(tag)) {
        TagEdit.add => true,
        TagEdit.remove => false,
        TagEdit.keep => _count(tag) == _total ? true : (_count(tag) == 0 ? false : null),
      };

  /// 押すたびに「すべてに付ける → すべてから外す → 元のまま」の順に切り替える。
  /// すべてに付いている・どれにも付いていないタグは、元のままと反対の状態を行き来する。
  void _cycle(String tag) {
    final count = _count(tag);
    final next = switch (_edit(tag)) {
      TagEdit.keep => count == _total ? TagEdit.remove : TagEdit.add,
      TagEdit.add => count == 0 ? TagEdit.keep : TagEdit.remove,
      TagEdit.remove => count == _total ? TagEdit.keep : (count == 0 ? TagEdit.add : TagEdit.keep),
    };
    setState(() => next == TagEdit.keep ? _edits.remove(tag) : _edits[tag] = next);
  }

  List<String> get _tags => [..._newTags, ...widget.allTags];

  String? _existing(String name) {
    final key = tagKey(name);
    for (final t in _tags) {
      if (tagKey(t) == key) return t;
    }
    return null;
  }

  /// 入力したタグを、選んだすべての書籍に付ける。同じタグがあればそれを使う。
  void _addInput() {
    final name = _input.text.trim();
    if (name.isEmpty) return;
    setState(() {
      final tag = _existing(name);
      if (tag == null) {
        _newTags.insert(0, name);
        _edits[name] = TagEdit.add;
      } else if (_count(tag) < _total) {
        _edits[tag] = TagEdit.add;
      } else {
        _edits.remove(tag);
      }
      _input.clear();
    });
    _inputFocus.requestFocus();
  }

  /// 実際に変わるものだけ（付けるタグはまだ付いていない書籍があるもの、外すタグは付いている書籍があるもの）。
  Map<String, TagEdit> get _effective => {
        for (final MapEntry(key: tag, value: e) in _edits.entries)
          if ((e == TagEdit.add && _count(tag) < _total) || (e == TagEdit.remove && _count(tag) > 0)) tag: e,
      };

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final query = normalizeForSearch(_input.text.trim());
    final shown = [
      for (final t in _tags)
        if (query.isEmpty || normalizeForSearch(t).contains(query)) t,
    ];
    final typed = _input.text.trim();
    final canCreate = typed.isNotEmpty && _existing(typed) == null;
    final effective = _effective;
    return AlertDialog(
      title: Text(l.bulkTagsTitle(_total)),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _input,
              focusNode: _inputFocus,
              autofocus: true,
              decoration: InputDecoration(
                hintText: l.bulkTagsInputHint,
                prefixIcon: const Icon(Icons.sell_outlined),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _addInput(),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (canCreate)
                      ListTile(
                        leading: const Icon(Icons.add),
                        title: Text(l.bulkTagsCreate(typed)),
                        onTap: _addInput,
                      ),
                    for (final t in shown)
                      CheckboxListTile(
                        tristate: true,
                        value: _value(t),
                        onChanged: (_) => _cycle(t),
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(t),
                        subtitle: Text(l.bulkTagsHolders(_count(t), _total)),
                      ),
                    if (shown.isEmpty && !canCreate)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(l.bulkTagsNoTags, style: theme.textTheme.bodySmall),
                      ),
                  ],
                ),
              ),
            ),
            const Divider(height: 24),
            // 変わる内容。タグをたくさん変えても、ダイアログからはみ出さないようにする
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 96),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (effective.isEmpty)
                      Text(l.bulkTagsNoChange, style: theme.textTheme.bodySmall)
                    else
                      for (final MapEntry(key: tag, value: e) in effective.entries)
                        Text(
                          e == TagEdit.add
                              ? l.bulkTagsWillAdd(tag, _total - _count(tag))
                              : l.bulkTagsWillRemove(tag, _count(tag)),
                          style: theme.textTheme.bodySmall,
                        ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(
          onPressed: effective.isEmpty ? null : () => Navigator.pop(context, effective),
          child: Text(l.apply),
        ),
      ],
    );
  }
}
