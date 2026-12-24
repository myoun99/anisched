import 'dart:convert';

export 'device_settings_io.dart'
    if (dart.library.js_interop) 'device_settings_web.dart';

/// Light or dark, or whatever the system says.
enum ThemeChoice {
  system,
  light,
  dark;

  static ThemeChoice parse(Object? v) =>
      values.where((e) => e.name == v).firstOrNull ?? system;
}

/// The UI language: the device's, or one the app ships.
enum LanguageChoice {
  device(null),
  en('en'),
  ja('ja'),
  ko('ko'),
  fr('fr'),
  zhHans('zh-Hans');

  const LanguageChoice(this.tag);

  /// BCP 47 tag; null = follow the device.
  final String? tag;

  static LanguageChoice parse(Object? v) =>
      values.where((e) => e.tag != null && e.tag == v).firstOrNull ?? device;
}

/// Actions a key combination can run, by id — the keys of
/// [DeviceSettings.shortcuts]. More join this list as they get shortcuts.
abstract final class ShortcutAction {
  static const undo = 'undo';
  static const redo = 'redo';
  // The file menu (Anicel's): new, open, save, save as.
  static const fileNew = 'fileNew';
  static const fileOpen = 'fileOpen';
  static const fileSave = 'fileSave';
  static const fileSaveAs = 'fileSaveAs';
}

/// The default key combinations: `Ctrl`/`Cmd`, `Shift`, `Alt` and a key,
/// joined by `+`. Apple devices ([apple]) use `Cmd`.
Map<String, List<String>> defaultShortcuts({required bool apple}) => apple
    ? const {
        ShortcutAction.undo: ['Cmd+Z'],
        ShortcutAction.redo: ['Cmd+Shift+Z'],
        ShortcutAction.fileNew: ['Cmd+N'],
        ShortcutAction.fileOpen: ['Cmd+O'],
        ShortcutAction.fileSave: ['Cmd+S'],
        ShortcutAction.fileSaveAs: ['Cmd+Shift+S'],
      }
    : const {
        ShortcutAction.undo: ['Ctrl+Z'],
        ShortcutAction.redo: ['Ctrl+Shift+Z', 'Ctrl+Y'],
        ShortcutAction.fileNew: ['Ctrl+N'],
        ShortcutAction.fileOpen: ['Ctrl+O'],
        ShortcutAction.fileSave: ['Ctrl+S'],
        ShortcutAction.fileSaveAs: ['Ctrl+Shift+S'],
      };

/// What span the calendar charts show (유저 2026-11-30: a year view
/// joins): the usual running days from today, a month, or a year.
enum ChartPeriod {
  running,
  month,
  year;

  static ChartPeriod parse(Object? v) =>
      values.where((e) => e.name == v).firstOrNull ?? running;
}

/// The charts whose ruler rows can be shown or hidden.
enum RulerTab { timeline, work }

/// A row of a chart's date ruler.
enum RulerRow {
  year(true),
  month(true),
  weekday(true);

  const RulerRow(this.shownByDefault);

  /// Shown until this device chooses otherwise.
  final bool shownByDefault;
}

/// Which ruler rows a chart shows.
typedef RulerRows = ({bool year, bool month, bool weekday});

/// Where the timer's pill was put: which side, and how far [down] the
/// room it has (0 the top, 1 the bottom) — a share, so it keeps its place
/// when the room shrinks or the device turns.
typedef PillPlace = ({bool left, double down});

/// Until it is dragged: the bottom right.
const PillPlace defaultPillPlace = (left: false, down: 1);

/// Preferences of THIS device — kept on the device, never in the
/// document, so opening the document elsewhere does not change how that
/// device looks (docs/storage.md). Work rules (rounding, day start, rest
/// days, lanes, week start) stay in the document's `settings` table.
///
/// A small JSON text, read once and written whole on every change: a file
/// in the app container on devices ([loadDeviceSettings] in
/// `device_settings_io.dart`), the browser's localStorage on the web.
class DeviceSettings {
  DeviceSettings._(
    this._write,
    this._theme,
    this._language,
    this._period,
    this._shortcuts,
    this._ruler,
    this._statsDetail,
    this._pastPeriodsOpen,
    this._pill,
  );

  /// Settings read from [json] (null, unreadable or partial gives the
  /// defaults) that hand their JSON to [write] on every change.
  factory DeviceSettings.fromJson(String? json, void Function(String) write) {
    Object? map;
    try {
      map = json == null ? null : jsonDecode(json);
    } on FormatException {
      map = null;
    }
    final m = map is Map ? map : const {};
    return DeviceSettings._(
      write,
      ThemeChoice.parse(m['themeMode']),
      LanguageChoice.parse(m['language']),
      // Files from before the year view kept a month toggle.
      m['monthView'] == true
          ? ChartPeriod.month
          : ChartPeriod.parse(m['chartPeriod']),
      {
        if (m['shortcuts'] case final Map<Object?, Object?> keys)
          for (final MapEntry(:key, :value) in keys.entries)
            if (key is String && value is List)
              key: [
                for (final v in value)
                  if (v is String) v,
              ],
      },
      {
        if (m['rulerRows'] case final Map<Object?, Object?> tabs)
          for (final tab in RulerTab.values)
            if (tabs[tab.name] case final Map<Object?, Object?> rows)
              tab: {
                for (final row in RulerRow.values)
                  if (rows[row.name] case final bool on) row: on,
              },
      },
      m['statsDetail'] == true,
      (m['pastPeriodsOpen'] ?? m['pastMonthsOpen']) == true,
      switch (m['timerPill']) {
        {'left': final bool left, 'down': final num down}
            when down >= 0 && down <= 1 =>
          (left: left, down: down.toDouble()),
        _ => defaultPillPlace,
      },
    );
  }

  final void Function(String json) _write;
  ThemeChoice _theme;
  LanguageChoice _language;
  ChartPeriod _period;
  final Map<String, List<String>> _shortcuts;
  final Map<RulerTab, Map<RulerRow, bool>> _ruler;
  bool _statsDetail;
  bool _pastPeriodsOpen;
  PillPlace _pill;

  /// Where the timer's pill floats. Default: [defaultPillPlace].
  PillPlace get timerPill => _pill;

  set timerPill(PillPlace v) {
    _pill = v;
    _save();
  }

  /// The month and year views show the past months or years unfolded.
  /// Default: off.
  bool get pastPeriodsOpen => _pastPeriodsOpen;

  set pastPeriodsOpen(bool on) {
    _pastPeriodsOpen = on;
    _save();
  }

  /// The statistics show the per-cut drill-down. Default: off.
  bool get statsDetail => _statsDetail;

  set statsDetail(bool on) {
    _statsDetail = on;
    _save();
  }

  /// Default: [ThemeChoice.system].
  ThemeChoice get themeMode => _theme;

  set themeMode(ThemeChoice v) {
    _theme = v;
    _save();
  }

  /// Default: [LanguageChoice.device].
  LanguageChoice get language => _language;

  set language(LanguageChoice v) {
    _language = v;
    _save();
  }

  /// The span the calendar charts show. Default: [ChartPeriod.running].
  ChartPeriod get chartPeriod => _period;

  set chartPeriod(ChartPeriod v) {
    _period = v;
    _save();
  }

  /// Key combinations per action ([ShortcutAction]): this device's
  /// choices over [defaultShortcuts]. An empty list turns an action's
  /// keys off.
  Map<String, List<String>> shortcuts({required bool apple}) => {
    ...defaultShortcuts(apple: apple),
    ..._shortcuts,
  };

  /// Sets [action]'s key combinations; null goes back to the default.
  void setShortcut(String action, List<String>? keys) {
    if (keys == null) {
      _shortcuts.remove(action);
    } else {
      _shortcuts[action] = List.unmodifiable(keys);
    }
    _save();
  }

  /// The ruler rows [tab] shows: this device's choices over the defaults
  /// (all on).
  RulerRows rulerRows(RulerTab tab) {
    bool on(RulerRow r) => _ruler[tab]?[r] ?? r.shownByDefault;
    return (
      year: on(RulerRow.year),
      month: on(RulerRow.month),
      weekday: on(RulerRow.weekday),
    );
  }

  /// Shows or hides [row] of [tab]'s ruler.
  void setRulerRow(RulerTab tab, RulerRow row, bool on) {
    (_ruler[tab] ??= {})[row] = on;
    _save();
  }

  void _save() => _write(
    jsonEncode({
      'themeMode': _theme.name,
      if (_language.tag != null) 'language': _language.tag,
      if (_period != ChartPeriod.running) 'chartPeriod': _period.name,
      if (_shortcuts.isNotEmpty) 'shortcuts': _shortcuts,
      if (_statsDetail) 'statsDetail': true,
      if (_pastPeriodsOpen) 'pastPeriodsOpen': true,
      if (_pill != defaultPillPlace)
        'timerPill': {'left': _pill.left, 'down': _pill.down},
      if (_ruler.isNotEmpty)
        'rulerRows': {
          for (final MapEntry(key: tab, value: rows) in _ruler.entries)
            tab.name: {
              for (final MapEntry(key: row, value: on) in rows.entries)
                row.name: on,
            },
        },
    }),
  );
}
