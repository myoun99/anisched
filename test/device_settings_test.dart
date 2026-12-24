import 'dart:io';

import 'package:anisched/src/services/device_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('anisched_device'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('defaults, then kept across a reload', () {
    final s = loadDeviceSettings(tmp.path);
    expect(s.themeMode, ThemeChoice.system);
    expect(s.language, LanguageChoice.device);

    s
      ..themeMode = ThemeChoice.dark
      ..language = LanguageChoice.zhHans;
    final again = loadDeviceSettings(tmp.path);
    expect(again.themeMode, ThemeChoice.dark);
    expect(again.language, LanguageChoice.zhHans);
    expect(again.language.tag, 'zh-Hans');

    again.language = LanguageChoice.device;
    expect(loadDeviceSettings(tmp.path).language, LanguageChoice.device);
  });

  test('the chart period, past periods and stats detail are kept, off by '
      'default; an older file\'s month toggle reads as the month view', () {
    final s = loadDeviceSettings(tmp.path);
    expect(
      (s.chartPeriod, s.statsDetail, s.pastPeriodsOpen),
      (ChartPeriod.running, false, false),
    );
    s
      ..chartPeriod = ChartPeriod.year
      ..statsDetail = true
      ..pastPeriodsOpen = true;
    final again = loadDeviceSettings(tmp.path);
    expect(
      (again.chartPeriod, again.statsDetail, again.pastPeriodsOpen),
      (ChartPeriod.year, true, true),
    );
    expect(again.themeMode, ThemeChoice.system);

    final old = DeviceSettings.fromJson(
      '{"monthView": true, "pastMonthsOpen": true}',
      (_) {},
    );
    expect((old.chartPeriod, old.pastPeriodsOpen), (ChartPeriod.month, true));
    expect(
      DeviceSettings.fromJson('{"chartPeriod": "decade"}', (_) {}).chartPeriod,
      ChartPeriod.running,
    );
  });

  test('the timer\'s pill stays where it was put; nonsense reads as the '
      'bottom right', () {
    final s = loadDeviceSettings(tmp.path);
    expect(s.timerPill, defaultPillPlace);
    s.timerPill = (left: true, down: 0.25);
    expect(loadDeviceSettings(tmp.path).timerPill, (left: true, down: 0.25));
    for (final bad in ['{"left": true}', '{"left": 1, "down": 0}', '7']) {
      final d = DeviceSettings.fromJson('{"timerPill": $bad}', (_) {});
      expect(d.timerPill, defaultPillPlace, reason: bad);
    }
    final far = DeviceSettings.fromJson(
      '{"timerPill": {"left": true, "down": 7}}',
      (_) {},
    );
    expect(far.timerPill, defaultPillPlace);
  });

  test('shortcuts: platform defaults, a choice kept, back to default', () {
    final s = loadDeviceSettings(tmp.path);
    expect(s.shortcuts(apple: false)[ShortcutAction.redo], [
      'Ctrl+Shift+Z',
      'Ctrl+Y',
    ]);
    expect(s.shortcuts(apple: true)[ShortcutAction.undo], ['Cmd+Z']);

    s.setShortcut(ShortcutAction.undo, ['Alt+Backspace']);
    final again = loadDeviceSettings(tmp.path);
    expect(again.shortcuts(apple: true)[ShortcutAction.undo], [
      'Alt+Backspace',
    ]);
    expect(again.shortcuts(apple: true)[ShortcutAction.redo], ['Cmd+Shift+Z']);

    again.setShortcut(ShortcutAction.undo, null);
    expect(loadDeviceSettings(tmp.path).shortcuts(apple: false), {
      ShortcutAction.undo: ['Ctrl+Z'],
      ShortcutAction.redo: ['Ctrl+Shift+Z', 'Ctrl+Y'],
      ShortcutAction.fileNew: ['Ctrl+N'],
      ShortcutAction.fileOpen: ['Ctrl+O'],
      ShortcutAction.fileSave: ['Ctrl+S'],
      ShortcutAction.fileSaveAs: ['Ctrl+Shift+S'],
    });
    expect(s.shortcuts(apple: true)[ShortcutAction.fileSaveAs], [
      'Cmd+Shift+S',
    ]);
  });

  test('ruler rows: no year by default, a choice kept', () {
    final s = loadDeviceSettings(tmp.path);
    expect(s.rulerRows, defaultRulerRows);
    s.rulerRows = (year: true, month: true, weekday: false);
    expect(loadDeviceSettings(tmp.path).rulerRows, (
      year: true,
      month: true,
      weekday: false,
    ));
  });

  test('ruler rows chosen when each chart had its own are kept: the '
      'schedule\'s first, a row never chosen as it is by default', () {
    RulerRows of(String rows) =>
        DeviceSettings.fromJson('{"rulerRows": $rows}', (_) {}).rulerRows;
    expect(
      of(
        '{"timeline": {"year": true, "month": true, "weekday": false}, '
        '"work": {"year": false, "month": true, "weekday": true}}',
      ),
      (year: true, month: true, weekday: false),
    );
    expect(of('{"work": {"month": false}}'), (
      year: false,
      month: false,
      weekday: true,
    ));
    expect(of('7'), defaultRulerRows);
  });

  test('a damaged file gives the defaults', () {
    File('${tmp.path}/device.json').writeAsStringSync('{nope');
    final s = loadDeviceSettings(tmp.path);
    expect(s.themeMode, ThemeChoice.system);
    expect(s.language, LanguageChoice.device);
  });
}
