import 'dart:convert';
import 'dart:typed_data';

import 'package:colophon/app.dart';
import 'package:colophon/data/book_repository.dart';
import 'package:colophon/l10n/app_localizations.dart';
import 'package:colophon/models/book.dart';
import 'package:colophon/services/backup.dart';
import 'package:colophon/state/settings_controller.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

/// 保存ダイアログの代わりに、渡されたファイル名と中身を記録する。
class _FakeFilePicker extends FilePickerPlatform {
  String? fileName;
  Uint8List? bytes;

  String get text => utf8.decode(bytes!);

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    this.fileName = fileName;
    this.bytes = bytes;
    return Uri.file('/saved/$fileName');
  }
}

void main() {
  final ja = lookupAppLocalizations(const Locale('ja'));

  final notes = [
    Note(category: NoteCategory.impression, page: 12, body: '面白い', favorite: true),
    Note(category: NoteCategory.impression, body: '感想その2'),
    Note(category: NoteCategory.learning, body: '学んだこと', favorite: true),
    Note(body: '分類なしのメモ\n2行目', favorite: true),
  ];

  group('ノートのテキスト', () {
    test('先頭に書籍名・著者・訳者を書き、選んだノートを1行ずつ空けて並べる', () {
      final book = sampleBook(title: 'サピエンス全史', notes: notes);
      expect(
        exportNotesText(book, [notes[0], notes[3]], ja),
        'サピエンス全史\n'
        '著者: ユヴァル・ノア・ハラリ\n'
        '翻訳者: 柴田裕之\n'
        '========================================\n'
        '\n'
        '- ★ [感想] p.12\n'
        '  面白い\n'
        '\n'
        '- ★\n'
        '  分類なしのメモ\n'
        '  2行目\n',
      );
    });

    test('著者・訳者がなければその行を書かない', () {
      final book = sampleBook(title: '無名の本', author: null, translator: ' ');
      expect(exportNotesText(book, [notes[1]], ja), '無名の本\n========================================\n\n- [感想]\n  感想その2\n');
    });

    test('ファイル名に使えない文字は置き換え、末尾のピリオドと空白は取り除く', () {
      expect(fileNameStem('a/b:c*d?  e. '), 'a_b_c_d_ e');
      expect(fileNameStem('...'), '');
      expect(fileNameStem('.NET入門'), '_NET入門', reason: '先頭のピリオドは隠しファイルになる');
      expect(fileNameStem('con'), 'con_', reason: 'Windows の予約名');
      expect(fileNameStem('Console'), 'Console');
    });
  });

  group('書籍の画面から書き出す', () {
    late BookRepository repo;
    late _FakeFilePicker picker;
    late FilePickerPlatform original;

    setUp(() {
      repo = newRepository();
      original = FilePickerPlatform.instance;
      picker = _FakeFilePicker();
      FilePickerPlatform.instance = picker;
    });
    tearDown(() {
      FilePickerPlatform.instance = original;
      repo.db.close();
    });

    Future<void> openBook(WidgetTester tester, String title) async {
      SharedPreferences.setMockInitialValues({'language': 'ja'});
      final settings = SettingsController(await SharedPreferences.getInstance());
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ColophonApp(settings: settings, repository: repo));
      await tester.pumpAndSettle();
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }

    Finder checkbox(String label) => find.widgetWithText(CheckboxListTile, label);

    testWidgets('分類と★付きだけで絞り込み、どちらにも当てはまるノートを「書籍名_ノート.txt」に書き出す', (tester) async {
      repo.saveBook(sampleBook(title: '書き出す本', notes: notes));
      await openBook(tester, '書き出す本');

      await tester.tap(find.byTooltip('ノートを書き出す'));
      await tester.pumpAndSettle();

      expect(find.text('4件のノートを書き出します'), findsOneWidget, reason: '最初はノートのある分類をすべて選んでいる');
      expect(tester.widget<CheckboxListTile>(checkbox('メモ (0)')).onChanged, isNull, reason: 'ノートのない分類は押せない');

      await tester.tap(checkbox('学び (1)'));
      await tester.pumpAndSettle();
      expect(find.text('3件のノートを書き出します'), findsOneWidget);
      await tester.tap(checkbox('★付き（お気に入り）のノートだけ'));
      await tester.pumpAndSettle();
      expect(find.text('2件のノートを書き出します'), findsOneWidget);

      await tester.tap(find.text('書き出す'));
      await tester.pumpAndSettle();

      expect(picker.fileName, '書き出す本_ノート.txt');
      expect(picker.text, contains('面白い'));
      expect(picker.text, contains('分類なしのメモ'));
      expect(picker.text, isNot(contains('感想その2')), reason: '★なし');
      expect(picker.text, isNot(contains('学んだこと')), reason: '選んでいない分類');
      expect(find.text('エクスポートしました。'), findsOneWidget);
    });

    testWidgets('分類をすべて外すと書き出せない', (tester) async {
      repo.saveBook(sampleBook(title: '書き出す本', notes: [notes[1]]));
      await openBook(tester, '書き出す本');
      await tester.tap(find.byTooltip('ノートを書き出す'));
      await tester.pumpAndSettle();

      expect(tester.widget<CheckboxListTile>(checkbox('★付き（お気に入り）のノートだけ')).onChanged, isNull,
          reason: '★付きのノートがなければ押せない');
      await tester.tap(checkbox('感想 (1)'));
      await tester.pumpAndSettle();

      expect(find.text('書き出すノートが選ばれていません'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, '書き出す')).onPressed, isNull);
    });

    testWidgets('ノートのない書籍では、書き出すノートがないと知らせる', (tester) async {
      repo.saveBook(sampleBook(title: 'ノートなし'));
      await openBook(tester, 'ノートなし');
      await tester.tap(find.byTooltip('ノートを書き出す'));
      await tester.pumpAndSettle();

      expect(find.text('この書籍には書き出すノートがありません。'), findsOneWidget);
      expect(picker.fileName, isNull);
    });

    testWidgets('編集中に未保存の変更があれば、保存してから保存した内容を書き出す', (tester) async {
      repo.saveBook(sampleBook(title: '旧題', notes: [notes[0]]));
      await openBook(tester, '旧題');
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, '旧題'), '新題');
      await tester.pump();

      await tester.tap(find.byTooltip('ノートを書き出す'));
      await tester.pumpAndSettle();
      expect(find.text('保存してから書き出しますか？'), findsOneWidget);
      await tester.tap(find.text('保存して書き出す'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('書き出す'));
      await tester.pumpAndSettle();

      expect(repo.getAllBooks().single.title, '新題');
      expect(picker.fileName, '新題_ノート.txt');
      expect(picker.text, startsWith('新題\n'));
    });

    testWidgets('保存の確認でキャンセルすれば、保存も書き出しもしない', (tester) async {
      repo.saveBook(sampleBook(title: '旧題', notes: [notes[0]]));
      await openBook(tester, '旧題');
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, '旧題'), '新題');
      await tester.pump();

      await tester.tap(find.byTooltip('ノートを書き出す'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();

      expect(repo.getAllBooks().single.title, '旧題');
      expect(find.text('ノートを書き出す'), findsNothing, reason: '選択のダイアログは開かない');
      expect(picker.fileName, isNull);
    });
  });
}
