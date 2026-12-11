import 'search.dart' show tagKey;

/// 一括タグ編集での、タグ1つの扱い。
enum TagEdit {
  /// 今のまま（一部の書籍にだけ付いているタグは、一部のまま残る）
  keep,

  /// 選んだすべての書籍に付ける
  add,

  /// 選んだすべての書籍から外す
  remove,
}

/// 書籍ごとのタグ [before]（書籍の id → タグ）に [edits] を当て、タグが変わる書籍だけを返す。
///
/// タグは [tagKey] で比べる（「SF」と「ｓｆ」は同じタグ）。付けるタグがその書籍にすでにあれば、
/// 今の表記のまま残す。
Map<int, List<String>> applyTagEdits(Map<int, List<String>> before, Map<String, TagEdit> edits) {
  final add = [
    for (final e in edits.entries)
      if (e.value == TagEdit.add) e.key,
  ];
  final remove = {
    for (final e in edits.entries)
      if (e.value == TagEdit.remove) tagKey(e.key),
  };
  final result = <int, List<String>>{};
  before.forEach((id, tags) {
    final next = [
      for (final t in tags)
        if (!remove.contains(tagKey(t))) t,
    ];
    for (final t in add) {
      if (!next.any((n) => tagKey(n) == tagKey(t))) next.add(t);
    }
    if (!sameTags(tags, next)) result[id] = next;
  });
  return result;
}

/// 2つのタグの並びが、表記の違い（[tagKey]）と順番を除いて同じか。
bool sameTags(List<String> a, List<String> b) {
  final ka = {for (final t in a) tagKey(t)};
  final kb = {for (final t in b) tagKey(t)};
  return ka.length == kb.length && ka.containsAll(kb);
}
