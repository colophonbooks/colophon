import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:colophon/l10n/app_localizations.dart';
import 'package:colophon/models/book.dart';
import 'package:colophon/services/markdown_export.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'helpers.dart';

Uint8List _png() => img.encodePng(img.Image(width: 2, height: 3));

void main() {
  final ja = lookupAppLocalizations(const Locale('ja'));

  test('front matter に書誌情報を、本文に書籍名・書影・ノートを書く', () {
    final book = sampleBook(
      uuid: 'u-1',
      title: 'サピエンス全史: 上',
      isbn: '9784309226712',
      status: ReadingStatus.stopped,
      progress: 30,
      readDates: [const LocalDate(2025, 5, 5)],
      tags: ['歴史', 'He said "hi"'],
      notes: [
        Note(category: NoteCategory.excerpt, page: 7, body: '一行目\n二行目', favorite: true),
        Note(body: '分類なし'),
        Note(category: NoteCategory.memo, body: ''),
      ],
    );
    expect(
      bookMarkdown(book, ja, coverPath: 'covers/サピエンス全史_ 上.png'),
      '---\n'
      'title: "サピエンス全史: 上"\n'
      'author: "ユヴァル・ノア・ハラリ"\n'
      'translator: "柴田裕之"\n'
      'isbn: "9784309226712"\n'
      'status: stopped\n'
      'progress: 30\n'
      'read_dates:\n'
      '  - "2025-05-05"\n'
      'tags:\n'
      '  - "歴史"\n'
      '  - "He said \\"hi\\""\n'
      'cover: "covers/サピエンス全史_ 上.png"\n'
      'created: "2026-01-02T03:04:05.000Z"\n'
      'updated: "2026-01-02T03:04:05.000Z"\n'
      'uuid: "u-1"\n'
      '---\n'
      '\n'
      '# サピエンス全史: 上\n'
      '\n'
      '![書影](covers/%E3%82%B5%E3%83%94%E3%82%A8%E3%83%B3%E3%82%B9%E5%85%A8%E5%8F%B2_%20%E4%B8%8A.png)\n'
      '\n'
      '## ノート\n'
      '\n'
      '### 1. 抜粋 p.7 ★\n'
      '\n'
      '一行目\n'
      '二行目\n'
      '\n'
      '### 2.\n'
      '\n'
      '分類なし\n'
      '\n'
      '### 3. メモ\n',
    );
  });

  test('書影のリンクは丸括弧も符号化し、対になっていない「)」でリンクが切れないようにする', () {
    final md = bookMarkdown(sampleBook(title: 'Smile :)'), ja, coverPath: 'covers/Smile _).jpg');
    expect(md, contains('![書影](covers/Smile%20_%29.jpg)'));
  });

  test('読書中・中断以外では、保持している割合を書かない', () {
    final md = bookMarkdown(sampleBook(status: ReadingStatus.finished, progress: 80), ja);
    expect(md, contains('status: finished\n'));
    expect(md, isNot(contains('progress:')));
  });

  test('1冊1ファイルにし、書影は covers/ に入れる。同じ名前（大文字小文字の違いだけも）には番号を付ける', () async {
    final books = [
      Book(uuid: 'u-dune', title: 'Dune', cover: _png(), coverType: 'image/png', createdAt: DateTime.utc(2026), updatedAt: DateTime.utc(2026)),
      sampleBook(title: 'DUNE'),
      sampleBook(title: 'a/b'),
    ];
    final archive = ZipDecoder().decodeBytes(await exportMarkdownZip(books, ja));
    expect(archive.files.map((f) => f.name), unorderedEquals(['covers/Dune.png', 'Dune.md', 'DUNE (2).md', 'a_b.md']));
    final dune = utf8.decode(archive.findFile('Dune.md')!.content);
    expect(dune, contains('cover: "covers/Dune.png"'));
    expect(dune, contains('![書影](covers/Dune.png)'));
    expect(utf8.decode(archive.findFile('DUNE (2).md')!.content), isNot(contains('cover:')));
  });
}
