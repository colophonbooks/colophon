import 'package:colophon/app.dart';
import 'package:colophon/data/book_repository.dart';
import 'package:colophon/models/book.dart';
import 'package:colophon/services/daily_passage.dart';
import 'package:colophon/state/settings_controller.dart';
import 'package:colophon/ui/common.dart';
import 'package:colophon/ui/daily_passage_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

void main() {
  int dayNumber(LocalDate d) => DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(2000)).inDays;
  LocalDate addDays(LocalDate d, int days) => LocalDate.fromDateTime(DateTime(d.year, d.month, d.day + days));

  group('一節の選び方', () {
    const date = LocalDate(2026, 12, 11);
    final candidates = List.generate(7, (i) => i);

    test('候補がなければ選ばない', () {
      expect(pickDailyPassage(<int>[], date), isNull);
    });

    test('同じ日なら何度選んでも同じ一節になる', () {
      final first = pickDailyPassage(candidates, date);
      for (var i = 0; i < 5; i++) {
        expect(pickDailyPassage(candidates, date), first);
      }
    });

    test('一巡するまで同じ一節は出ず、どの候補も1回ずつ出る', () {
      // 一巡の始まりの日を探す
      var start = date;
      while (dayNumber(start) % candidates.length != 0) {
        start = addDays(start, 1);
      }
      for (var round = 0; round < 3; round++) {
        final picked = [
          for (var i = 0; i < candidates.length; i++)
            pickDailyPassage(candidates, addDays(start, round * candidates.length + i)),
        ];
        expect(picked.toSet(), candidates.toSet(), reason: '$round 巡目');
      }
    });

    test('「ほかの一節」は、その日の順のまま先へ進み、一巡すると元に戻る', () {
      final picked = [for (var skip = 0; skip < candidates.length; skip++) pickDailyPassage(candidates, date, skip: skip)];
      expect(picked.toSet(), candidates.toSet());
      expect(pickDailyPassage(candidates, date, skip: candidates.length), picked.first);
    });

    test('並べ方は日付だけで決まる（版が変わってもパソコン間でそろうよう、結果を固定して確かめる）', () {
      final ten = List.generate(10, (i) => i);
      expect([for (var i = 0; i < 10; i++) pickDailyPassage(ten, addDays(date, i))], _expectedTenDays);
    });
  });

  group('書籍一覧の今日の一節', () {
    late BookRepository repo;
    late SharedPreferences prefs;

    setUp(() {
      repo = newRepository();
      dailyPassageToday = () => const LocalDate(2026, 12, 11);
    });
    tearDown(() {
      repo.db.close();
      dailyPassageToday = LocalDate.today;
    });

    Future<SettingsController> pumpApp(WidgetTester tester, {bool enabled = true}) async {
      SharedPreferences.setMockInitialValues({'language': 'ja', 'dailyPassage': enabled});
      prefs = await SharedPreferences.getInstance();
      final settings = SettingsController(prefs);
      tester.view.physicalSize = const Size(1000, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ColophonApp(settings: settings, repository: repo));
      await tester.pumpAndSettle();
      return settings;
    }

    /// 同じ保存値のままアプリを起動し直す。
    Future<void> restart(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(ColophonApp(settings: SettingsController(prefs), repository: repo));
      await tester.pumpAndSettle();
    }

    final card = find.byType(Card);
    Finder inCard(Finder f) => find.descendant(of: find.byType(DailyPassageCard), matching: f);
    final title = find.text('今日の一節');

    void saveFavorites(List<String> bodies) {
      for (final (i, body) in bodies.indexed) {
        repo.saveBook(sampleBook(title: '本$i', notes: [Note(uuid: 'n$i', body: body, favorite: true)]));
      }
    }

    testWidgets('初期状態では出さない', (tester) async {
      saveFavorites(['お気に入りの一節']);
      SharedPreferences.setMockInitialValues({'language': 'ja'});
      final settings = SettingsController(await SharedPreferences.getInstance());
      await tester.pumpWidget(ColophonApp(settings: settings, repository: repo));
      await tester.pumpAndSettle();

      expect(title, findsNothing);
    });

    testWidgets('有効にすると、お気に入りのノートを書名・分類・ページと一緒に出し、「本を開く」でその本を開く', (tester) async {
      repo.saveBook(sampleBook(title: '候補の本', author: '著者A', notes: [
        Note(body: 'ふつうのノート'),
        Note(body: 'お気に入りの一節', favorite: true, category: NoteCategory.learning, page: 12),
      ]));
      await pumpApp(tester);

      expect(title, findsOneWidget);
      expect(inCard(find.text('お気に入りの一節')), findsOneWidget);
      expect(inCard(find.text('候補の本  著者A')), findsOneWidget);
      expect(inCard(find.text('学び  ·  p.12')), findsOneWidget);
      expect(inCard(find.text('ほかの一節')), findsNothing, reason: '候補が1件なら出さない');

      await tester.tap(inCard(find.text('本を開く')));
      await tester.pumpAndSettle();
      expect(find.text('編集'), findsOneWidget);
    });

    testWidgets('お気に入りのノートがなければ、有効でも出さない', (tester) async {
      repo.saveBook(sampleBook(notes: [Note(body: 'ふつうのノート')]));
      await pumpApp(tester);

      expect(title, findsNothing);
      expect(card, findsNothing);
    });

    testWidgets('「ほかの一節」を押すと、別のお気に入りに替わる', (tester) async {
      const bodies = ['一節A', '一節B', '一節C'];
      saveFavorites(bodies);
      await pumpApp(tester);

      String shown() => bodies.singleWhere((b) => inCard(find.text(b)).evaluate().isNotEmpty);
      final seen = {shown()};
      for (var i = 0; i < 2; i++) {
        await tester.tap(inCard(find.text('ほかの一節')));
        await tester.pumpAndSettle();
        seen.add(shown());
      }
      expect(seen, bodies.toSet(), reason: '押すたびに、まだ出ていない一節になる');
    });

    testWidgets('「今日は閉じる」で閉じ、起動し直してもその日は出さず、次の日にまた出す', (tester) async {
      saveFavorites(['一節A']);
      await pumpApp(tester);

      await tester.tap(find.byTooltip('今日は閉じる'));
      await tester.pumpAndSettle();
      expect(title, findsNothing);

      await restart(tester);
      expect(title, findsNothing);

      dailyPassageToday = () => const LocalDate(2026, 12, 12);
      await restart(tester);
      expect(title, findsOneWidget);
    });

    testWidgets('設定画面のスイッチで有効にできる', (tester) async {
      saveFavorites(['一節A']);
      final settings = await pumpApp(tester, enabled: false);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('設定'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('今日の一節を表示する'));
      await tester.pumpAndSettle();
      expect(settings.dailyPassage, isTrue);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(title, findsOneWidget);
    });

    testWidgets('検索結果でお気に入りを外すと、一覧に戻ったときに一節からも消える', (tester) async {
      saveFavorites(['外す一節']);
      await pumpApp(tester);
      expect(title, findsOneWidget);

      await tester.tap(find.byTooltip('検索'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '外す');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FavoriteButton));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(title, findsNothing);
    });
  });
}

/// 候補 0〜9 で、2026-12-11 から10日間に選ばれる一節。並べ方を変えると、利用者の一節が一斉に変わるので注意。
const _expectedTenDays = [7, 6, 3, 5, 2, 1, 0, 9, 8, 3];
