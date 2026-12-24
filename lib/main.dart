import 'dart:async';

import 'package:flutter/material.dart';

import 'boot.dart';
import 'src/controllers/timer_cut.dart';
import 'src/platform/splash.dart';
import 'src/services/catalogue_store.dart';
import 'src/services/device_settings.dart';
import 'src/services/document_session.dart';
import 'src/services/sample_data.dart';
import 'src/services/work_timer.dart';
import 'src/ui/app.dart';
import 'src/ui/app_start.dart';
import 'src/ui/text/strings.dart';
import 'src/ui/theme.dart';
import 'src/ui/undo.dart';
import 'src/ui/views/chart.dart';
import 'src/ui/views/stats_view.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // The name and a spinner first; the app once everything is ready.
  runApp(const AppStart(load: _start));
  // The desktop start screen goes once this first frame is up.
  WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(closeSplash()));
}

Future<Widget> _start() async {
  final (:db, :reader, :session, :device, :deviceId) = await boot();
  // This device's own look (not in the document): theme and language.
  languageSetting.value = device.language;
  appLang.value = resolveLang(
    device.language,
    WidgetsBinding.instance.platformDispatcher.locales,
  );
  languageSetting.addListener(() => device.language = languageSetting.value);
  // This device's keys for undo and redo (settings can change them).
  shortcutKeys.value = device.shortcuts(apple: appleKeys);
  saveShortcut = (action, keys) {
    device.setShortcut(action, keys);
    shortcutKeys.value = device.shortcuts(apple: appleKeys);
  };
  // Each chart tab's ruler rows, as this device last left them.
  for (final tab in RulerTab.values) {
    final rows = rulerRows[tab]!..value = device.rulerRows(tab);
    rows.addListener(() {
      final r = rows.value;
      device
        ..setRulerRow(tab, RulerRow.year, r.year)
        ..setRulerRow(tab, RulerRow.month, r.month)
        ..setRulerRow(tab, RulerRow.weekday, r.weekday);
    });
  }
  // The charts' span (running, months, years), as this device last left
  // it.
  chartPeriod.value = device.chartPeriod;
  chartPeriod.addListener(() => device.chartPeriod = chartPeriod.value);
  // Their past bands open or shut, likewise.
  chartPastOpen.value = device.pastPeriodsOpen;
  chartPastOpen.addListener(() => device.pastPeriodsOpen = chartPastOpen.value);
  // Where the timer's pill was dragged to.
  pillPlace.value = device.timerPill;
  pillPlace.addListener(() => device.timerPill = pillPlace.value);
  // The statistics as summary or table, as this device last left them.
  statsAsTable.value = device.statsDetail;
  statsAsTable.addListener(() => device.statsDetail = statsAsTable.value);
  themeModeSetting.value = switch (device.themeMode) {
    ThemeChoice.system => ThemeMode.system,
    ThemeChoice.light => ThemeMode.light,
    ThemeChoice.dark => ThemeMode.dark,
  };
  themeModeSetting.addListener(
    () => device.themeMode = switch (themeModeSetting.value) {
      ThemeMode.system => ThemeChoice.system,
      ThemeMode.light => ThemeChoice.light,
      ThemeMode.dark => ThemeChoice.dark,
    },
  );
  final remote = ValueNotifier<RemoteCheck?>(null);
  // Save when the app leaves the screen; on return, take another device's
  // newer copy (or keep local work and snapshot theirs).
  AppLifecycleListener(
    onHide: () => unawaited(session.flush()),
    onPause: () => unawaited(session.flush()),
    onResume: () async => remote.value = await session.resume(),
    onDetach: () {
      unawaited(
        session.flush().whenComplete(() async {
          await reader.close();
          db.close();
        }),
      );
    },
  );
  unawaited(session.resume().then((r) => remote.value = r));
  return AnischedApp(
    reader: reader,
    store: CatalogueStore(db),
    timer: WorkTimerStore(db),
    session: session,
    remote: remote,
    deviceId: deviceId,
    // An empty document offers the example catalogue (first run), in the
    // language the screens show.
    onSample: (store, now) =>
        fillSample(store, now, lang: appLang.value.choice),
  );
}
