import 'package:colophon/app.dart';
import 'package:colophon/data/book_repository.dart';
import 'package:colophon/state/settings_controller.dart';
import 'package:colophon/ui/book_selection.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

void main() {
  late BookRepository repo;

  setUp(() => repo = newRepository());
  tearDown(() => repo.db.close());

  Future<SettingsController> pumpApp(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({'language': 'ja'});
    final settings = SettingsController(await SharedPreferences.getInstance());
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ColophonApp(settings: settings, repository: repo));
    await tester.pumpAndSettle();
    return settings;
  }

  /// 登録日の新しい順（一覧の並び）に、渡した順で並ぶよう登録する。
  List<int> saveBooks(List<(String, List<String>)> books) => [
        for (final (i, (title, tags)) in books.indexed)
          repo.saveBook(sampleBook(title: title, tags: tags, createdAt: DateTime.utc(2026, 1, 20 - i))),
      ];

  Future<void> tapWith(WidgetTester tester, LogicalKeyboardKey key, Finder target) async {
    await tester.sendKeyDownEvent(key);
    await tester.tap(target);
    await tester.sendKeyUpEvent(key);
    await tester.pumpAndSettle();
  }

  final dialog = find.byType(AlertDialog);
  Finder inDialog(Finder f) => find.descendant(of: dialog, matching: f);
  final selecting = find.textContaining('冊を選択中');

  group('書籍の選択', () {
    testWidgets('長押しで選択モードに入り、押すたびに選択を切り替え、×でやめる', (tester) async {
      saveBooks([('本A', []), ('本B', [])]);
      await pumpApp(tester);

      await tester.longPress(find.text('本A'));
      await tester.pumpAndSettle();
      expect(find.text('1冊を選択中'), findsOneWidget);
      expect(find.text('書籍を追加'), findsNothing, reason: '選択中は追加ボタンを隠す');

      await tester.tap(find.text('本B'));
      await tester.pumpAndSettle();
      expect(find.text('2冊を選択中'), findsOneWidget, reason: '選択モード中に押すと、本を開かずに選ぶ');

      await tester.tap(find.text('本A'));
      await tester.pumpAndSettle();
      expect(find.text('1冊を選択中'), findsOneWidget, reason: '選んでいる本を押すと外れる');

      await tester.tap(find.byTooltip('選択をやめる'));
      await tester.pumpAndSettle();
      expect(selecting, findsNothing);
      expect(find.text('書籍を追加'), findsOneWidget);

      await tester.tap(find.text('本A'));
      await tester.pumpAndSettle();
      expect(find.text('編集'), findsOneWidget, reason: '選択モードでなければ、押すと本を開く');
    });

    testWidgets('すべての本を外すと選択モードが終わる', (tester) async {
      saveBooks([('本A', [])]);
      await pumpApp(tester);

      await tester.longPress(find.text('本A'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('本A'));
      await tester.pumpAndSettle();

      expect(selecting, findsNothing);
    });

    testWidgets('Ctrl＋クリックで選び、Shift＋クリックで範囲を選び、Ctrl＋A ですべて選び、Esc でやめる', (tester) async {
      saveBooks([('本A', []), ('本B', []), ('本C', []), ('本D', [])]);
      await pumpApp(tester);

      await tapWith(tester, LogicalKeyboardKey.controlLeft, find.text('本B'));
      expect(find.text('1冊を選択中'), findsOneWidget);

      await tapWith(tester, LogicalKeyboardKey.shiftLeft, find.text('本D'));
      expect(find.text('3冊を選択中'), findsOneWidget, reason: '本B から本D まで');

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('4冊を選択中'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(selecting, findsNothing);
    });

    testWidgets('書影表示でも右クリックで選択モードに入り、選んだ本に印が付く', (tester) async {
      saveBooks([('本A', []), ('本B', [])]);
      final settings = await pumpApp(tester);
      await settings.setGridView(true);
      await tester.pumpAndSettle();

      // 書影の代わりの表紙にも書名が出るため、下の書名を押す
      await tester.tap(find.text('本A').last, buttons: kSecondaryButton);
      await tester.pumpAndSettle();

      expect(find.text('1冊を選択中'), findsOneWidget);
      Finder mark({required bool selected}) =>
          find.byWidgetPredicate((w) => w is SelectionMark && w.selected == selected);
      expect(mark(selected: true), findsOneWidget);
      expect(mark(selected: false), findsOneWidget);
    });

    testWidgets('選択モード中の「戻る」は、画面を閉じずに選択をやめる', (tester) async {
      saveBooks([('本A', [])]);
      await pumpApp(tester);
      await tester.tap(find.byTooltip('検索'));
      await tester.pumpAndSettle();

      await tester.longPress(find.text('本A'));
      await tester.pumpAndSettle();
      expect(find.text('1冊を選択中'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(selecting, findsNothing);
      expect(find.text('検索条件'), findsOneWidget, reason: '検索画面のまま');
    });
  });

  group('タグの一括編集', () {
    Future<void> openDialog(WidgetTester tester, List<String> titles) async {
      await tester.longPress(find.text(titles.first));
      await tester.pumpAndSettle();
      for (final t in titles.skip(1)) {
        await tester.tap(find.text(t));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('タグを編集'));
      await tester.pumpAndSettle();
    }

    CheckboxListTile tile(WidgetTester tester, String tag) =>
        tester.widget(find.widgetWithText(CheckboxListTile, tag));

    FilledButton applyButton(WidgetTester tester) => tester.widget(find.widgetWithText(FilledButton, '適用'));

    testWidgets('選んだ本のタグの付き具合を示し、付け外しした内容をまとめて保存する', (tester) async {
      final [a, b, c] = saveBooks([
        ('本A', ['SF', '歴史']),
        ('本B', ['SF']),
        ('本C', ['歴史']),
      ]);
      await pumpApp(tester);
      await openDialog(tester, ['本A', '本B']);

      expect(inDialog(find.text('2冊のタグを編集')), findsOneWidget);
      expect(tile(tester, 'SF').value, isTrue, reason: '2冊とも付いている');
      expect(tile(tester, '歴史').value, isNull, reason: '一部だけ付いている');
      expect(find.text('2冊中1冊に付いている'), findsOneWidget);
      expect(inDialog(find.text('変更はありません')), findsOneWidget);
      expect(applyButton(tester).onPressed, isNull, reason: '変更がなければ適用できない');

      await tester.tap(find.text('歴史'));
      await tester.pumpAndSettle();
      expect(tile(tester, '歴史').value, isTrue);
      expect(find.text('「歴史」を1冊に付ける'), findsOneWidget);

      await tester.tap(find.text('SF'));
      await tester.pumpAndSettle();
      expect(tile(tester, 'SF').value, isFalse);
      expect(find.text('「SF」を2冊から外す'), findsOneWidget);

      await tester.enterText(inDialog(find.byType(TextField)), '名作');
      await tester.pumpAndSettle();
      expect(find.text('「名作」を新しいタグとして付ける'), findsOneWidget);
      expect(find.widgetWithText(CheckboxListTile, 'SF'), findsNothing, reason: '入力した文字でタグを絞り込む');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(tile(tester, '名作').value, isTrue);
      expect(find.text('「名作」を2冊に付ける'), findsOneWidget);

      await tester.tap(find.text('適用'));
      await tester.pumpAndSettle();

      expect(repo.getBook(a)!.tags, unorderedEquals(['歴史', '名作']));
      expect(repo.getBook(b)!.tags, unorderedEquals(['歴史', '名作']));
      expect(repo.getBook(c)!.tags, ['歴史'], reason: '選んでいない本は変えない');
      expect(find.text('2冊のタグを変更しました。'), findsOneWidget);
      expect(selecting, findsNothing, reason: '適用したら選択をやめる');
      expect(find.textContaining('#名作'), findsNWidgets(2), reason: '一覧の表示も変わる');
      expect(find.textContaining('#SF'), findsNothing);
    });

    testWidgets('タグの欄は押すたびに「すべてに付ける→すべてから外す→元のまま」と切り替わる', (tester) async {
      saveBooks([
        ('本A', ['一部']),
        ('本B', []),
      ]);
      await pumpApp(tester);
      await openDialog(tester, ['本A', '本B']);

      final states = <bool?>[tile(tester, '一部').value];
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.text('一部'));
        await tester.pumpAndSettle();
        states.add(tile(tester, '一部').value);
      }
      expect(states, [null, true, false, null]);
    });

    testWidgets('「キャンセル」では何も変えない', (tester) async {
      final [a] = saveBooks([
        ('本A', ['SF']),
      ]);
      await pumpApp(tester);
      await openDialog(tester, ['本A']);

      await tester.tap(find.text('SF'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();

      expect(repo.getBook(a)!.tags, ['SF']);
      expect(find.text('1冊を選択中'), findsOneWidget, reason: '選択は続く');
    });

    testWidgets('「元に戻す」で元のタグに戻し、そのあいだにほかで変えられた本はそのままにする', (tester) async {
      final [a, b] = saveBooks([
        ('本A', ['SF']),
        ('本B', ['歴史']),
      ]);
      await pumpApp(tester);
      await openDialog(tester, ['本A', '本B']);
      await tester.enterText(inDialog(find.byType(TextField)), '名作');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.tap(find.text('適用'));
      await tester.pumpAndSettle();

      // 取り消す前に、本B のタグを別の操作（同期など）で変える
      repo.replaceTags({
        b: ['同期で付いたタグ'],
      });

      await tester.tap(find.text('元に戻す'));
      await tester.pumpAndSettle();

      expect(repo.getBook(a)!.tags, ['SF']);
      expect(repo.getBook(b)!.tags, ['同期で付いたタグ']);
      expect(repo.tagNames(), unorderedEquals(['SF', '同期で付いたタグ']), reason: '使われなくなった「名作」は消える');
    });

    testWidgets('検索結果でも選んでタグを編集でき、検索条件のタグにも反映される', (tester) async {
      final [a, _] = saveBooks([('本A', []), ('本B', [])]);
      await pumpApp(tester);
      await tester.tap(find.byTooltip('検索'));
      await tester.pumpAndSettle();

      await openDialog(tester, ['本A']);
      await tester.enterText(inDialog(find.byType(TextField)), '名作');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.tap(find.text('適用'));
      await tester.pumpAndSettle();

      expect(repo.getBook(a)!.tags, ['名作']);
      expect(selecting, findsNothing);
      await tester.tap(find.text('検索条件'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilterChip, '名作'), findsOneWidget, reason: '検索の対象を読み直している');
    });
  });
}
