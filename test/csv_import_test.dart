import 'dart:convert';
import 'dart:typed_data';

import 'package:colophon/app.dart';
import 'package:colophon/data/book_repository.dart';
import 'package:colophon/l10n/app_localizations.dart';
import 'package:colophon/models/book.dart';
import 'package:colophon/services/backup.dart';
import 'package:colophon/services/cp932_table.dart';
import 'package:colophon/services/csv_import.dart';
import 'package:colophon/services/text_encoding.dart';
import 'package:colophon/state/settings_controller.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

/// テスト用に、文字列を Windows の Shift_JIS（CP932）にする。
Uint8List encodeCp932(String s) {
  final reverse = <int, List<int>>{};
  final leads = [for (var b = 0x81; b <= 0x9F; b++) b, for (var b = 0xE0; b <= 0xFC; b++) b];
  for (var i = 0; i < cp932DoubleByteTable.length; i++) {
    // 同じ文字が複数の位置にあるときは後の位置（IBM 拡張文字の 0xFA〜）を使い、そこが読めることも確かめる
    final code = cp932DoubleByteTable.codeUnitAt(i);
    if (code != 0xFFFD) reverse[code] = [leads[i ~/ 189], 0x40 + i % 189];
  }
  return Uint8List.fromList([
    for (final c in s.codeUnits)
      ...(c < 0x80 ? [c] : (c >= 0xFF61 && c <= 0xFF9F) ? [c - 0xFF61 + 0xA1] : reverse[c]!),
  ]);
}

const goodreadsHeader = 'Book Id,Title,Author,Author l-f,Additional Authors,ISBN,ISBN13,My Rating,Average Rating,'
    'Publisher,Binding,Number of Pages,Year Published,Original Publication Year,Date Read,Date Added,Bookshelves,'
    'Bookshelves with positions,Exclusive Shelf,My Review,Spoiler,Private Notes,Read Count,Owned Copies';

void main() {
  final ja = lookupAppLocalizations(const Locale('ja'));
  final en = lookupAppLocalizations(const Locale('en'));
  final now = DateTime.utc(2026, 12, 8, 1, 2, 3);

  group('CSV の解析', () {
    test('引用符の中の区切り・改行・「""」と、CRLF の行区切りを扱える', () {
      expect(parseCsv('a,"b,c","d\r\ne","f""g"\r\n1,,3'), [
        ['a', 'b,c', 'd\r\ne', 'f"g'],
        ['1', '', '3'],
      ]);
    });

    test('列の途中の「"」は文字として扱い、後ろの列や行を飲み込まない', () {
      expect(parseCsv('12" Vinyl,b\nc,d\n'), [['12" Vinyl', 'b'], ['c', 'd']]);
    });

    test('最後の行に改行がなくても読む', () {
      expect(parseCsv('a,b\nc,d'), [['a', 'b'], ['c', 'd']]);
    });
  });

  group('文字コード', () {
    test('BOM 付き・BOM なしの UTF-8 はそのまま読む', () {
      expect(decodeTextFile([0xEF, 0xBB, 0xBF, ...utf8.encode('火車')]), '火車');
      expect(decodeTextFile(utf8.encode('火車')), '火車');
    });

    test('UTF-8 として読めなければ Shift_JIS として読み、Windows の拡張文字（髙・﨑・①）も読める', () {
      expect(decodeTextFile(encodeCp932('髙橋 山﨑 ① ～ ｶﾀｶﾅ')), '髙橋 山﨑 ① ～ ｶﾀｶﾅ');
    });
  });

  group('Goodreads', () {
    final csv = '$goodreadsHeader\n'
        '2767052,"The Hunger Games (The Hunger Games, #1)",Suzanne Collins,"Collins, Suzanne",'
        'Someone Else,"=""0439023483""","=""9780439023481""",4,4.33,Scholastic Press,Hardcover,374,2008,2008,'
        '2024/03/05,2024/01/10,"favorites, read, dystopia","favorites (#3), read (#1), dystopia (#1)",read,'
        '"Great book.<br/><br/>Tom &amp; Jerry",,"my private, note",1,0\n'
        '1,Stopped Book,Author A,,,"=""""","=""""",0,3.9,,,,,,,2025/06/01,did-not-finish,,did-not-finish,,,,0,0\n'
        '2,Wanted Book,Author B,,,"=""""","=""""",0,3.9,,,,,,,2025/07/01,"to-read, sf",,to-read,,,,0,0\n'
        '3,Now Reading,Author C,,,"=""""","=""""",0,3.9,,,,,,,,currently-reading,,currently-reading,,,,0,0\n';

    test('書誌・ステータス・読了日・登録日・タグ・評価・レビュー・非公開メモを取り込む', () {
      final result = readCsvImport(utf8.encode(csv), ja, now: now);
      expect(result.source, CsvSource.goodreads);
      expect(result.books.map((b) => b.title), ['The Hunger Games (The Hunger Games, #1)', 'Stopped Book', 'Wanted Book', 'Now Reading']);

      final b = result.books.first;
      expect(b.author, 'Suzanne Collins, Someone Else');
      expect(b.publisher, 'Scholastic Press');
      expect(b.isbn, '9780439023481', reason: 'ISBN13 を優先し、="..." の記号は除く');
      expect(b.status, ReadingStatus.finished);
      expect(b.readDates, [const LocalDate(2024, 3, 5)]);
      expect(b.createdAt, DateTime(2024, 1, 10).toUtc());
      expect(b.tags, ['favorites', 'dystopia'], reason: 'ステータスの棚はタグにしない');
      expect(b.notes.map((n) => (n.category, n.body)), [
        (NoteCategory.impression, 'Goodreadsの評価：★4'),
        (NoteCategory.impression, 'Great book.\n\nTom & Jerry'),
        (NoteCategory.memo, 'my private, note'),
      ]);
    });

    test('did-not-finish は中断、to-read は未読（棚の名前をタグに残す）、currently-reading は読書中にする', () {
      final books = readCsvImport(utf8.encode(csv), ja, now: now).books;
      expect(books[1].status, ReadingStatus.stopped);
      expect(books[1].tags, isEmpty);
      expect(books[1].isbn, isNull);
      expect(books[1].notes, isEmpty, reason: '評価 0 は評価なし');
      expect(books[2].status, ReadingStatus.unread);
      expect(books[2].tags, ['to-read', 'sf']);
      expect(books[3].status, ReadingStatus.reading);
      expect(books[3].createdAt, now, reason: '登録日がなければ取り込んだ時刻');
    });

    test('独自の排他の棚は、読みやめた棚（dnf など）なら中断にし、どの棚もタグとして残す', () {
      final csv = '$goodreadsHeader\n'
          '1,A,X,,,,,0,0,,,,,,,,dnf,,dnf,,,,0,0\n'
          '2,B,X,,,,,0,0,,,,,,,,"owned, classics",,owned,,,,0,0\n';
      final books = readCsvImport(utf8.encode(csv), ja, now: now).books;
      expect(books[0].status, ReadingStatus.stopped);
      expect(books[0].tags, ['dnf']);
      expect(books[1].status, ReadingStatus.unset);
      expect(books[1].tags, ['owned', 'classics']);
    });

    test('CRLF の改行は LF にそろえ、HTML の文字参照を戻し、空になったレビューはノートにしない', () {
      final csv = '$goodreadsHeader\r\n'
          '1,A,X,,,,,0,0,,,,,,,,,,read,"It&#8217;s &#x41; &amp;lt;b&amp;gt;",,"line1\r\nline2",0,0\r\n'
          '2,B,X,,,,,0,0,,,,,,,,,,read,<br/>,,,0,0\r\n';
      final books = readCsvImport(utf8.encode(csv), ja, now: now).books;
      expect(books[0].notes.map((n) => n.body), ['It\u2019s A &lt;b&gt;', 'line1\nline2']);
      expect(books[1].notes, isEmpty);
    });

    test('評価のノートは表示言語で書く', () {
      final b = readCsvImport(utf8.encode(csv), en, now: now).books.first;
      expect(b.notes.first.body, 'Goodreads rating: ★4');
    });

    test('同じ CSV を2回取り込んでも、ISBN のない本まで二重に登録しない', () {
      final repo = newRepository();
      addTearDown(repo.db.close);
      final first = applyImport(repo, readCsvImport(utf8.encode(csv), ja).books, ImportMode.merge);
      final second = applyImport(repo, readCsvImport(utf8.encode(csv), ja).books, ImportMode.merge);
      expect((first.added, first.skipped), (4, 0));
      expect((second.added, second.skipped), (0, 4));
    });
  });

  group('ブクログ', () {
    test('列名の行がない Shift_JIS の CSV を、公開されている列の並びで読む', () {
      final csv = '1,4167110067,9784167110062,本,4,読み終わった,面白かった,小説 文春文庫,自分用メモ,'
          '2020-08-03 12:34:56,2020-09-01 00:00:00,火車,宮部みゆき,文藝春秋,1998,小説,590\r\n'
          '1,4101000018,,本,0,読みたい,,,,2021-01-02 03:04:05,0000-00-00 00:00:00,髙橋さんの本,髙橋,新潮社,2000,,,\r\n'
          '1,B00TEST000,,本,,積読,,,,2021-01-02 03:04:05,,電子の本,著者,出版社,2000,,,\r\n';
      final result = readCsvImport(encodeCp932(csv), ja, now: now);
      expect(result.source, CsvSource.booklog);

      final b = result.books[0];
      expect(b.title, '火車');
      expect(b.author, '宮部みゆき');
      expect(b.publisher, '文藝春秋');
      expect(b.isbn, '9784167110062');
      expect(b.status, ReadingStatus.finished);
      expect(b.readDates, [const LocalDate(2020, 9, 1)]);
      expect(b.createdAt, DateTime(2020, 8, 3, 12, 34, 56).toUtc());
      expect(b.tags, ['小説', '文春文庫']);
      expect(b.notes.map((n) => (n.category, n.body)), [
        (NoteCategory.impression, 'ブクログの評価：★4'),
        (NoteCategory.impression, '面白かった'),
        (NoteCategory.memo, '自分用メモ'),
      ]);

      final wanted = result.books[1];
      expect(wanted.title, '髙橋さんの本');
      expect(wanted.status, ReadingStatus.unread);
      expect(wanted.tags, ['読みたい'], reason: '「積読」と区別できるよう元の状態を残す');
      expect(wanted.isbn, '4101000018', reason: '13桁ISBN が空なら、ISBN として正しいアイテムID を使う');
      expect(wanted.readDates, isEmpty, reason: '0000-00-00 は読了日なし');

      final ebook = result.books[2];
      expect(ebook.status, ReadingStatus.unread);
      expect(ebook.tags, isEmpty);
      expect(ebook.isbn, isNull, reason: 'ISBN でないアイテムID は使わない');
    });

    test('実際の書き出しと同じ形（全列を引用符で囲む17列・CRLF・列の中の改行・カンマ区切りのタグ・電子書籍）を読む', () {
      // 2026-12-10 にブクログから書き出したファイルと同じ形。本文は作り直した
      final csv = '"1","404400174X","9784044001742","","4","読み終わった","原文と邦訳,\r\n読みやすい",'
          '"古典,中国古典","非公開メモ,\r\n2行目","2026-12-08 17:57:14","2026-12-10 00:00:00",'
          '"貞観政要 (角川ソフィア文庫)","湯浅邦弘","KADOKAWA","2017","本","208"\r\n'
          '"1","4620327832","9784620327839","","0","読みたい","","","","2026-12-10 12:04:23","",'
          '"銃を置け、戦争を終わらせよう","?村薫","毎日新聞出版","2023","本",""\r\n'
          '"7","044909","","","0","読みたい","","","","2026-12-10 12:11:59","","アイヌ神謡集","知里 幸恵","青空文庫","2008","電子書籍",""\r\n';
      final result = readCsvImport(encodeCp932(csv), ja, now: now);
      expect(result.source, CsvSource.booklog);
      expect(result.books, hasLength(3));

      final b = result.books[0];
      expect((b.title, b.author, b.publisher, b.isbn), ('貞観政要 (角川ソフィア文庫)', '湯浅邦弘', 'KADOKAWA', '9784044001742'));
      expect(b.status, ReadingStatus.finished);
      expect(b.readDates, [const LocalDate(2026, 12, 10)]);
      expect(b.createdAt, DateTime(2026, 12, 8, 17, 57, 14).toUtc());
      expect(b.tags, ['古典', '中国古典']);
      expect(b.notes.map((n) => (n.category, n.body)), [
        (NoteCategory.impression, 'ブクログの評価：★4'),
        (NoteCategory.impression, '原文と邦訳,\n読みやすい'),
        (NoteCategory.memo, '非公開メモ,\n2行目'),
      ]);

      final wanted = result.books[1];
      expect(wanted.author, '?村薫', reason: 'ブクログが Shift_JIS で表せない字（髙）を「?」にして書き出すため、元の字には戻せない');
      expect(wanted.status, ReadingStatus.unread);
      expect(wanted.tags, ['読みたい']);
      expect(wanted.notes, isEmpty, reason: '評価 0・空のレビューやメモはノートにしない');

      final ebook = result.books[2];
      expect(ebook.title, 'アイヌ神謡集');
      expect(ebook.isbn, isNull, reason: '電子書籍（サービスID 7）のアイテムID は ISBN ではない');
    });

    test('列名の行があれば、列の並びが違っても列名で読む（UTF-8・BOM 付きも可）', () {
      const csv = 'タイトル,作者名,読書状況,アイテムID,サービスID,非公開メモ\n火車,宮部みゆき,いま読んでる,4167110067,1,メモ\n';
      final result = readCsvImport([0xEF, 0xBB, 0xBF, ...utf8.encode(csv)], ja, now: now);
      expect(result.source, CsvSource.booklog);
      final b = result.books.single;
      expect((b.title, b.author, b.status, b.isbn), ('火車', '宮部みゆき', ReadingStatus.reading, '4167110067'));
      expect(b.notes.single.body, 'メモ');
    });

    test('英語の画面では評価のノートのサービス名を Booklog と書く', () {
      const csv = 'タイトル,評価,読書状況,アイテムID\n火車,5,読み終わった,4167110067\n';
      expect(readCsvImport(utf8.encode(csv), en, now: now).books.single.notes.single.body, 'Booklog rating: ★5');
    });
  });

  test('どちらの形式でもない CSV は読み込まない', () {
    expect(() => readCsvImport(utf8.encode('name,price\napple,100\n'), ja), throwsA(isA<UnknownCsvException>()));
    expect(() => readCsvImport(<int>[], ja), throwsA(isA<UnknownCsvException>()));
  });

  group('インポートの画面', () {
    late BookRepository repo;
    late FilePickerPlatform original;

    setUp(() {
      repo = newRepository();
      original = FilePickerPlatform.instance;
    });
    tearDown(() {
      FilePickerPlatform.instance = original;
      repo.db.close();
    });

    testWidgets('CSV では「置き換える」を出さずに追加だけを選べ、追加した冊数を知らせる', (tester) async {
      repo.saveBook(sampleBook(title: '元からある本'));
      FilePickerPlatform.instance = _FakePicker('goodreads_library_export.csv',
          utf8.encode('$goodreadsHeader\n9,Imported,Author,,,,,0,0,,,,,,,2025/01/01,,,read,,,,1,0\n'));
      SharedPreferences.setMockInitialValues({'language': 'ja'});
      final settings = SettingsController(await SharedPreferences.getInstance());
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ColophonApp(settings: settings, repository: repo));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('インポート').last);
      await tester.pump();
      // CSV は別 Isolate で読むため、テストの仮想時間ではなく実際の時間で読み終わるのを待つ
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await tester.pumpAndSettle();

      expect(find.text('Goodreads の CSV に1冊の書籍が見つかりました。'), findsOneWidget);
      expect(find.text('すべて置き換える'), findsNothing);
      await tester.tap(find.text('追加する'));
      await tester.pumpAndSettle();

      expect(repo.getAllBooks().map((b) => b.title), unorderedEquals(['元からある本', 'Imported']));
    });
  });
}

final class _FakeFile extends PlatformFile {
  _FakeFile(this.name, this.bytes);

  @override
  final String name;
  final List<int> bytes;

  @override
  Uri get uri => Uri.file('/picked/$name');
  @override
  get xFile => throw UnimplementedError();
  @override
  int? lengthSync() => bytes.length;
  @override
  Future<int?> length() async => bytes.length;
  @override
  Future<Uint8List> readAsBytes() async => Uint8List.fromList(bytes);
  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(Uint8List.fromList(bytes));
}

class _FakePicker extends FilePickerPlatform {
  _FakePicker(this.name, this.bytes);

  final String name;
  final List<int> bytes;

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async =>
      _FakeFile(name, bytes);
}
