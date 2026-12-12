import 'package:colophon/app.dart';
import 'package:colophon/data/book_repository.dart';
import 'package:colophon/state/settings_controller.dart';
import 'package:colophon/state/sync_controller.dart';
import 'package:colophon/sync/drive_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';
import 'sync_fakes.dart';

void main() {
  late BookRepository repo;
  late MemoryDriveStore drive;

  setUp(() {
    repo = newRepository();
    drive = MemoryDriveStore();
  });
  tearDown(() => repo.db.close());

  Future<void> pumpApp(WidgetTester tester, {required bool notice, required SyncController sync}) async {
    SharedPreferences.setMockInitialValues({'language': 'ja'});
    final settings = SettingsController(await SharedPreferences.getInstance());
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ColophonApp(settings: settings, repository: repo, sync: sync, syncFormatNotice: notice));
    await tester.pumpAndSettle();
  }

  const title = 'ほかのパソコンも更新してください';

  testWidgets('前の版の本棚を移行して同期にログインしていれば、ほかのパソコンの更新を一度だけ促す', (tester) async {
    await pumpApp(tester, notice: true, sync: fakeSyncController(repo, drive: drive, account: fakeAccount()));

    expect(find.text(title), findsOneWidget);
    expect(find.textContaining('読書ステータスに「中断」が加わり'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text(title), findsNothing);

    // 設定の変更などで画面が作り直されても、もう出さない
    await tester.tap(find.byTooltip('書影で表示'));
    await tester.pumpAndSettle();
    expect(find.text(title), findsNothing);
  });

  testWidgets('同期にログインしていなければ出さない', (tester) async {
    await pumpApp(tester, notice: true, sync: fakeSyncController(repo, drive: drive));
    expect(find.text(title), findsNothing);
  });

  testWidgets('前の版の本棚を移行していなければ（新しく使い始めた・すでに移行済み）、ログイン中でも出さない', (tester) async {
    await pumpApp(tester, notice: false, sync: fakeSyncController(repo, drive: drive, account: fakeAccount()));
    expect(find.text(title), findsNothing);
  });
}
