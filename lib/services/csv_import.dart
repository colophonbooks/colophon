import 'dart:isolate';

import 'package:uuid/uuid.dart';

import '../l10n/app_localizations.dart';
import '../models/book.dart';
import 'app_clock.dart';
import 'isbn.dart';
import 'search.dart';
import 'text_encoding.dart';

/// 取り込める CSV の書き出し元。
enum CsvSource {
  goodreads,
  booklog;

  /// サービス名。ブクログだけは日本語の画面で日本語の名前にする。
  String label(AppLocalizations l) => switch (this) {
        goodreads => 'Goodreads',
        booklog => l.sourceBooklog,
      };
}

/// Goodreads・ブクログのどちらの形式でもない CSV。
class UnknownCsvException implements Exception {}

/// CSV から読み込んだ書籍。
class CsvImport {
  const CsvImport(this.source, this.books);

  final CsvSource source;
  final List<Book> books;
}

/// Goodreads またはブクログの CSV を読む。文字コード（UTF-8／Shift_JIS）と書き出し元は中身から判断する。
///
/// 書籍の ID は書き出し元の ID から決まった値にする。同じ CSV を2回取り込んでも、
/// ISBN のない本まで二重に登録されないようにするため。
CsvImport readCsvImport(List<int> bytes, AppLocalizations l, {DateTime? now}) {
  // Windows で作られた CSV では、引用符の中（複数行のレビューなど）の改行も CRLF になる。
  // そのままノートに入れると改行が混ざるため、先に LF へそろえる
  final text = decodeTextFile(bytes).replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final rows = parseCsv(text).where((r) => r.any((c) => c.trim().isNotEmpty)).toList();
  if (rows.isEmpty) throw UnknownCsvException();
  final at = now ?? AppClock.now();
  final header = [for (final c in rows.first) c.trim()];

  if (header.contains('Title') && header.contains('Exclusive Shelf')) {
    final books = [for (final r in rows.skip(1)) ?_goodreadsBook(_Row(header, r), l, at)];
    return CsvImport(CsvSource.goodreads, books);
  }
  if (_booklogHeaderNames.any(header.contains) && header.contains('タイトル')) {
    return CsvImport(CsvSource.booklog, [for (final r in rows.skip(1)) ?_booklogBook(_Row(header, r), l, at)]);
  }
  // ブクログの書き出しには列名の行がないため、決まった列の並びで読む
  if (rows.every(_looksLikeBooklogRow)) {
    return CsvImport(CsvSource.booklog, [for (final r in rows) ?_booklogBook(_Row(_booklogColumns, r), l, at)]);
  }
  throw UnknownCsvException();
}

/// [readCsvImport] を別 Isolate で行う。何千冊もの CSV でも画面を止めないため。
/// 画面側の関数の中で Isolate.run に直接クロージャを渡すと、BuildContext などの送れない値まで
/// 一緒に送ろうとして失敗することがあるため、ここで受け渡す値を限定する。
Future<CsvImport> readCsvImportInBackground(List<int> bytes, AppLocalizations l) =>
    Isolate.run(() => readCsvImport(bytes, l));

// ---------------------------------------------------------------------------
// CSV の解析（RFC 4180）
// ---------------------------------------------------------------------------

/// CSV を行と列に分ける。引用符で囲んだ列の中の区切り・改行・「""」（引用符そのもの）に対応する。
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  var i = 0;
  void endField() {
    row.add(field.toString());
    field.clear();
  }

  void endRow() {
    endField();
    rows.add(row);
    row = <String>[];
  }

  while (i < text.length) {
    final c = text[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        field.write(c);
      }
    } else if (c == '"' && field.isEmpty) {
      // 列の途中の「"」（インチ記号など）は文字として扱う。引用の始まりとみなすと後ろの列や行を飲み込む
      quoted = true;
    } else if (c == ',') {
      endField();
    } else if (c == '\r' || c == '\n') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      endRow();
    } else {
      field.write(c);
    }
    i++;
  }
  if (field.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

/// 1行分の列を、列名で取り出す。
class _Row {
  _Row(List<String> header, this.cells) : _index = {for (final (i, h) in header.indexed) h: i};

  final Map<String, int> _index;
  final List<String> cells;

  /// 列 [name] の値（前後の空白を除く）。列がない・空なら null。
  String? operator [](String name) {
    final i = _index[name];
    if (i == null || i >= cells.length) return null;
    final v = cells[i].trim();
    return v.isEmpty ? null : v;
  }

  /// [names] のうち、値の入っている最初の列の値。
  String? firstOf(List<String> names) {
    for (final name in names) {
      if (this[name] case final v?) return v;
    }
    return null;
  }
}

// ---------------------------------------------------------------------------
// Goodreads
// ---------------------------------------------------------------------------

/// Goodreads の決まった本棚。タグとしては取り込まない（ステータスに置き換える）。
const _goodreadsStatusShelves = {'read', 'currently-reading', 'to-read', 'did-not-finish'};

/// 読むのをやめた本を入れる棚としてよく使われる名前（Goodreads の標準の棚にはない）。
const _goodreadsStoppedShelves = {'did-not-finish', 'dnf', 'abandoned'};

Book? _goodreadsBook(_Row r, AppLocalizations l, DateTime at) {
  final title = r['Title'];
  if (title == null) return null;
  final shelf = r['Exclusive Shelf'];
  final status = switch (shelf) {
    'read' => ReadingStatus.finished,
    'currently-reading' => ReadingStatus.reading,
    'to-read' => ReadingStatus.unread,
    final s? when _goodreadsStoppedShelves.contains(s.toLowerCase()) => ReadingStatus.stopped,
    _ => ReadingStatus.unset,
  };
  final tags = <String>[
    // 「読みたい本」を未読に置き換えると「持っている積読」と区別できなくなるため、元の棚の名前をタグで残す
    if (shelf == 'to-read') 'to-read',
    // 利用者が作った棚は、排他の棚（読み終えた・読みやめたなどの区分）でもタグとして残す
    if (shelf != null && !_goodreadsStatusShelves.contains(shelf.toLowerCase())) shelf,
    for (final s in _splitList(r['Bookshelves'], RegExp(',')))
      if (!_goodreadsStatusShelves.contains(s.toLowerCase())) s,
  ];
  final id = r['Book Id'];
  return _book(
    uuid: id == null ? null : 'goodreads:$id',
    title: title,
    author: [?r['Author'], ..._splitList(r['Additional Authors'], RegExp(','))].join(', '),
    publisher: r['Publisher'],
    isbn: _pickIsbn([r['ISBN13'], r['ISBN']]),
    status: status,
    readDates: [?_parseDate(r['Date Read'])],
    tags: tags,
    createdAt: _parseDateTime(r['Date Added']),
    notes: [
      ?_ratingNote(CsvSource.goodreads, r['My Rating'], l, at),
      if (r['My Review'] case final review?) Note(category: NoteCategory.impression, body: _htmlToText(review), createdAt: at),
      if (r['Private Notes'] case final memo?) Note(category: NoteCategory.memo, body: memo, createdAt: at),
    ],
    at: at,
  );
}

/// Goodreads のレビューは HTML（改行は <br/>）で書き出されるため、文字だけにする。
String _htmlToText(String html) => html
    .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
    .replaceAll(RegExp(r'<[^>]*>'), '')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&nbsp;', ' ')
    .replaceAllMapped(RegExp(r'&#(x[0-9a-fA-F]+|[0-9]+);'), (m) {
      final v = m[1]!;
      final code = v.startsWith('x') ? int.tryParse(v.substring(1), radix: 16) : int.tryParse(v);
      return code == null || code > 0x10FFFF ? m[0]! : String.fromCharCode(code);
    })
    // &amp; は最後に戻す（先に戻すと「&amp;lt;」が「<」になってしまう）
    .replaceAll('&amp;', '&')
    .trim();

// ---------------------------------------------------------------------------
// ブクログ
// ---------------------------------------------------------------------------

/// ブクログの書き出しの列の並び。実際の書き出し（2026-12-10）は「ページ数」までの17列で、「価格」の列はなかった。
const _booklogColumns = [
  'サービスID', 'アイテムID', '13桁ISBN', 'カテゴリ', '評価', '読書状況', 'レビュー', 'タグ',
  '読書メモ(非公開)', '登録日時', '読了日', 'タイトル', '作者名', '出版社名', '発行年', 'ジャンル', 'ページ数', '価格',
];

/// 列名の行があるときに、ブクログの CSV と見分けるための列名。
const _booklogHeaderNames = ['サービスID', 'アイテムID', '13桁ISBN', '読書状況'];

const _booklogStatuses = {'読みたい', 'いま読んでる', '読み終わった', '積読'};

/// 列名の行がないブクログの CSV の1行に見えるか（タイトルまでの列があり、読書状況の列が既知の値か空）。
bool _looksLikeBooklogRow(List<String> r) =>
    r.length >= 12 && (r[5].trim().isEmpty || _booklogStatuses.contains(r[5].trim())) && r[11].trim().isNotEmpty;

Book? _booklogBook(_Row r, AppLocalizations l, DateTime at) {
  final title = r['タイトル'];
  if (title == null) return null;
  final state = r['読書状況'];
  final itemId = r['アイテムID'];
  return _book(
    uuid: itemId == null ? null : 'booklog:${r['サービスID'] ?? ''}:$itemId',
    title: title,
    author: r['作者名'],
    publisher: r['出版社名'],
    // アイテムID は、本なら多くの場合 ISBN-10（Amazon の商品番号）
    isbn: _pickIsbn([r['13桁ISBN'], itemId]),
    status: switch (state) {
      '読み終わった' => ReadingStatus.finished,
      'いま読んでる' => ReadingStatus.reading,
      '積読' || '読みたい' => ReadingStatus.unread,
      _ => ReadingStatus.unset,
    },
    readDates: [?_parseDate(r['読了日'])],
    tags: [
      // 「読みたい」を未読に置き換えると「積読」と区別できなくなるため、元の状態をタグで残す
      if (state == '読みたい') '読みたい',
      // 実際の書き出しはカンマ区切り。公開されている情報には読点・空白の例もあるため、それでも分ける
      ..._splitList(r['タグ'], RegExp(r'[,、\s]+')),
    ],
    createdAt: _parseDateTime(r['登録日時']),
    notes: [
      ?_ratingNote(CsvSource.booklog, r['評価'], l, at),
      if (r['レビュー'] case final review?) Note(category: NoteCategory.impression, body: review, createdAt: at),
      if (r.firstOf(['読書メモ(非公開)', '非公開メモ', '読書メモ']) case final memo?)
        Note(category: NoteCategory.memo, body: memo, createdAt: at),
    ],
    at: at,
  );
}

// ---------------------------------------------------------------------------
// 共通
// ---------------------------------------------------------------------------

Book _book({
  required String? uuid,
  required String title,
  required String? author,
  required String? publisher,
  required String? isbn,
  required ReadingStatus status,
  required List<LocalDate> readDates,
  required List<String> tags,
  required DateTime? createdAt,
  required List<Note> notes,
  required DateTime at,
}) {
  final uniqueTags = <String>[];
  for (final t in tags) {
    if (!uniqueTags.any((u) => tagKey(u) == tagKey(t))) uniqueTags.add(t);
  }
  return Book(
    uuid: uuid == null ? const Uuid().v4() : const Uuid().v5(Namespace.url.value, 'colophon-import:$uuid'),
    title: title,
    author: author == null || author.isEmpty ? null : author,
    publisher: publisher,
    isbn: isbn,
    status: status,
    readDates: readDates,
    tags: uniqueTags,
    notes: [for (final n in notes) if (n.body.trim().isNotEmpty) n],
    createdAt: createdAt ?? at,
    updatedAt: at,
  );
}

/// 評価（1〜5）を「Goodreadsの評価：★4」のような感想のノートにする。0・空・範囲外は評価なし。
Note? _ratingNote(CsvSource source, String? value, AppLocalizations l, DateTime at) {
  final rating = int.tryParse(value ?? '');
  if (rating == null || rating < 1 || rating > 5) return null;
  return Note(category: NoteCategory.impression, body: l.importRatingNote(source.label(l), rating), createdAt: at);
}

/// 候補のうち正しい ISBN の最初のもの（記号を除いた数字だけ）。Goodreads は ="..." の形で書き出す。
String? _pickIsbn(List<String?> candidates) {
  for (final c in candidates) {
    final s = c?.replaceAll(RegExp(r'[="\s]'), '');
    if (s != null && s.isNotEmpty && isValidIsbn(s)) return normalizeIsbn(s);
  }
  return null;
}

List<String> _splitList(String? value, Pattern separator) =>
    [for (final s in (value ?? '').split(separator)) if (s.trim().isNotEmpty) s.trim()];

final _datePattern = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})(?:[ T](\d{1,2}):(\d{2})(?::(\d{2}))?)?');

/// 「2026/01/02」「2026-01-02 03:04:05」などの日付（時刻は無視）。0000-00-00 などの空の値は null。
LocalDate? _parseDate(String? s) {
  final m = _datePattern.firstMatch(s ?? '');
  if (m == null) return null;
  final d = LocalDate(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  return LocalDate.tryParse(d.toIso());
}

/// 日付と時刻（端末の時刻として読み、UTC にする）。時刻がなければその日の 0 時。
DateTime? _parseDateTime(String? s) {
  final date = _parseDate(s);
  if (date == null) return null;
  final m = _datePattern.firstMatch(s!)!;
  int part(int i) => m[i] == null ? 0 : int.parse(m[i]!);
  return DateTime(date.year, date.month, date.day, part(4), part(5), part(6)).toUtc();
}
