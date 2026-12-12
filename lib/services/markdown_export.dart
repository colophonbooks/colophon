import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../l10n/app_localizations.dart';
import '../l10n/labels.dart';
import '../models/book.dart';
import 'backup.dart';
import 'cover_image.dart';

/// Markdown の書き出しで書影を入れるフォルダ。
const markdownCoverDir = 'covers';

/// 1冊1ファイルの Markdown（Obsidian などのノートアプリで読める形）と書影を ZIP にまとめる。
/// ファイル名は書籍名にし、同じ名前になる書籍には「 (2)」などを付けて分ける。
/// ZIP 作成は書影が多いと重いため別 Isolate で行う。
Future<Uint8List> exportMarkdownZip(List<Book> books, AppLocalizations l) {
  final files = <(String, Uint8List, bool)>[];
  for (final (b, stem) in _withFileStems(books)) {
    String? coverPath;
    if (b.cover != null) {
      coverPath = '$markdownCoverDir/$stem.${extensionOfMime(b.coverType)}';
      files.add((coverPath, b.cover!, false));
    }
    files.add(('$stem.md', utf8.encode(bookMarkdown(b, l, coverPath: coverPath)), true));
  }
  return Isolate.run(() {
    final archive = Archive();
    for (final (path, bytes, compress) in files) {
      // 画像はすでに圧縮済みなので、再圧縮せずに格納する
      final file = ArchiveFile.bytes(path, bytes);
      if (!compress) file.compression = CompressionType.none;
      archive.addFile(file);
    }
    return ZipEncoder().encodeBytes(archive);
  });
}

/// 書籍ごとのファイル名（拡張子なし）。Windows・macOS は大文字と小文字を区別しないため、
/// それも同じ名前とみなして番号を付ける。
List<(Book, String)> _withFileStems(List<Book> books) {
  final used = <String>{};
  return [
    for (final b in books)
      (b, () {
        final base = fileNameStem(b.title).isEmpty ? 'book' : fileNameStem(b.title);
        var stem = base;
        for (var n = 2; !used.add(stem.toLowerCase()); n++) {
          stem = '$base ($n)';
        }
        return stem;
      }()),
  ];
}

/// Markdown のリンク先に書けるパス。Uri.encodeComponent は丸括弧を残すが、
/// 書籍名に対になっていない「)」があるとリンクがそこで切れるため、それも符号化する。
String _linkPath(String path) => path
    .split('/')
    .map((s) => Uri.encodeComponent(s).replaceAll('(', '%28').replaceAll(')', '%29'))
    .join('/');

/// 1冊分の Markdown。先頭の YAML（front matter）に書誌情報を、本文に書籍名・書影・ノートを書く。
/// front matter の項目名とステータスは、表示言語によらず同じ英語の名前にする（他のアプリで扱いやすいように）。
String bookMarkdown(Book b, AppLocalizations l, {String? coverPath}) {
  final out = StringBuffer()..writeln('---');
  // 文字列は JSON の書き方で引用符に入れる（YAML でもそのまま正しい文字列になり、記号で壊れない）
  void field(String key, String? value) {
    if (value != null && value.trim().isNotEmpty) out.writeln('$key: ${jsonEncode(value)}');
  }

  void list(String key, Iterable<String> values) {
    if (values.isEmpty) return;
    out.writeln('$key:');
    for (final v in values) {
      out.writeln('  - ${jsonEncode(v)}');
    }
  }

  field('title', b.title);
  field('author', b.author);
  field('translator', b.translator);
  field('supervisor', b.supervisor);
  field('publisher', b.publisher);
  field('isbn', b.isbn);
  field('edition', b.edition);
  out.writeln('status: ${b.status.code}');
  if (b.status.hasProgress && b.progress != null) out.writeln('progress: ${b.progress}');
  list('read_dates', b.readDates.map((d) => d.toIso()));
  list('tags', b.tags);
  field('cover', coverPath);
  field('created', b.createdAt.toUtc().toIso8601String());
  field('updated', b.updatedAt.toUtc().toIso8601String());
  field('uuid', b.uuid);
  out
    ..writeln('---')
    ..writeln()
    ..writeln('# ${b.title}');
  if (coverPath != null) {
    out
      ..writeln()
      ..writeln('![${l.coverSection}](${_linkPath(coverPath)})');
  }
  if (b.notes.isNotEmpty) {
    out
      ..writeln()
      ..writeln('## ${l.notesSection}');
    for (final (i, n) in b.notes.indexed) {
      // 見出しに通し番号を付け、分類もページもないノートでも見出しが空にならないようにする
      final head = [
        '${i + 1}.',
        if (n.category != null) l.category(n.category),
        if (n.page != null) 'p.${n.page}',
        if (n.favorite) '★',
      ].join(' ');
      out
        ..writeln()
        ..writeln('### $head');
      if (n.body.trim().isNotEmpty) {
        out
          ..writeln()
          ..writeln(n.body.trimRight());
      }
    }
  }
  return out.toString();
}
