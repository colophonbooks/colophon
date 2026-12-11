import 'package:colophon/data/book_repository.dart';
import 'package:colophon/models/book.dart';
import 'package:colophon/state/settings_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('初回は既定値になる', () async {
    SharedPreferences.setMockInitialValues({});
    final s = SettingsController(await SharedPreferences.getInstance());
    expect(s.hasChosenLanguage, isFalse);
    expect(s.autoResize, isTrue);
    expect(s.gridView, isFalse);
    expect(s.sort, BookSort.recent);
    expect(s.colorTheme, ColorThemeId.leather);
    expect(s.themeMode, ThemeMode.system);
    expect(s.exportTextWithCovers, isFalse);
    expect(s.dailyPassage, isFalse, reason: '今日の一節は、使う人が設定で有効にする');
    expect(s.dailyPassageHiddenOn, isNull);
  });

  test('ステータス順の並び方も保存され、次に起動したときに読み込まれる', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await SettingsController(prefs).setSort(BookSort.statusDescending);
    expect(SettingsController(prefs).sort, BookSort.statusDescending);
  });

  test('変更した設定は保存され、次に起動したときに読み込まれる', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final s = SettingsController(prefs);
    await s.setLanguage('fr');
    await s.setAutoResize(false);
    await s.setGridView(true);
    await s.setSort(BookSort.title);
    await s.setColorTheme(ColorThemeId.universal);
    await s.setThemeMode(ThemeMode.dark);
    await s.setExportTextWithCovers(true);
    await s.setDailyPassage(true);
    await s.hideDailyPassage(const LocalDate(2026, 12, 11));

    final reloaded = SettingsController(prefs);
    expect(reloaded.locale, const Locale('fr'));
    expect(reloaded.autoResize, isFalse);
    expect(reloaded.gridView, isTrue);
    expect(reloaded.sort, BookSort.title);
    expect(reloaded.colorTheme, ColorThemeId.universal);
    expect(reloaded.themeMode, ThemeMode.dark);
    expect(reloaded.exportTextWithCovers, isTrue);
    expect(reloaded.dailyPassage, isTrue);
    expect(reloaded.dailyPassageHiddenOn, const LocalDate(2026, 12, 11));
  });

  test('すべて初期化すると、保存値も消えて言語選択からやり直しになる', () async {
    SharedPreferences.setMockInitialValues({
      'language': 'ja',
      'colorTheme': 'rose',
      'gridView': true,
      'dailyPassage': true,
      'dailyPassageHiddenOn': '2026-12-11',
    });
    final prefs = await SharedPreferences.getInstance();
    final s = SettingsController(prefs);

    await s.resetAll();

    expect(s.hasChosenLanguage, isFalse);
    expect(s.colorTheme, ColorThemeId.leather);
    expect(s.gridView, isFalse);
    expect(s.dailyPassage, isFalse);
    expect(s.dailyPassageHiddenOn, isNull);
    expect(prefs.getKeys(), isEmpty);
  });

  test('保存値が壊れていても既定値で起動する', () async {
    SharedPreferences.setMockInitialValues({'sort': 'xxx', 'colorTheme': 'unknown', 'themeMode': '???'});
    final s = SettingsController(await SharedPreferences.getInstance());
    expect(s.sort, BookSort.recent);
    expect(s.colorTheme, ColorThemeId.leather);
    expect(s.themeMode, ThemeMode.system);
  });
}
