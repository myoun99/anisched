// Run by test/time_zone_test.dart, once for each time zone (`TZ` is read
// when a process starts, so a zone needs a process of its own):
//   TZ=America/New_York dart run test/zones/probe.dart
// Checks the user's days there and exits with 1 at the first wrong one.
import 'dart:io';

import 'package:anisched/src/core/clock.dart';
import 'package:anisched/src/services/device_settings.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/sample_data.dart';
import 'package:anisched/src/services/schema.dart';
import 'package:anisched/src/services/work_timer.dart';
import 'package:sqlite3/sqlite3.dart';

var _checked = 0;

void same(String what, Object? found, Object? wanted) {
  if (found is Iterable) found = found.toList();
  if ('$found' != '$wanted') {
    stderr.writeln('$what\n  found:  $found\n  wanted: $wanted');
    exit(1);
  }
  _checked++;
}

/// A store whose now is [now] — given as an instant in UTC, so no check
/// leans on the clock answering in local time.
(CatalogueStore, WorkTimerStore) at(DateTime now) {
  final db = sqlite3.openInMemory();
  migrate(db);
  return (
    CatalogueStore(db, clock: () => now.toUtc()),
    WorkTimerStore(db, clock: () => now.toUtc()),
  );
}

/// One part with one LO cut, due in ten days.
void card(CatalogueStore s, DateTime now) {
  final w = s.createWork('W');
  final lo = s.stages(w).firstWhere((x) => x.name == 'LO').id;
  final ep = s.addEpisode(w, '1');
  final part = s.addPart(ep, 'A');
  s
    ..addTask(lo, cutId: s.addCut(ep, '1', partId: part))
    ..setPartDue(part, lo, DateTime(now.year, now.month, now.day + 10, 23, 59));
}

void main(List<String> args) {
  same(
    'the process is in the zone asked for',
    args.single,
    [
      DateTime(2027, 1, 15).timeZoneOffset.inMinutes,
      DateTime(2027, 7, 15).timeZoneOffset.inMinutes,
    ].join('/'),
  );
  same('now is said in the user\'s zone', systemClock().isUtc, false);

  // Evening and early morning: one of them is another day in UTC, in
  // every zone but UTC itself.
  for (final hour in [0, 6, 12, 20, 23]) {
    final now = DateTime(2026, 12, 24, hour, 30);
    final today = DateTime(2026, 12, 24);
    final (s, _) = at(now);

    // A day off is kept on its own date, given as a local date or as a
    // chart's day (UTC midnight).
    s
      ..addRestDays(today, end: DateTime(2026, 12, 25))
      ..addEvent(date: DateTime.utc(2027, 1, 2), title: 'E');
    same('$hour: days off', s.restDays().map((e) => e.date.day), [24, 25]);
    same(
      '$hour: an event on a chart\'s day',
      s
          .events(from: DateTime(2027, 1, 2), to: DateTime(2027, 1, 3))
          .values
          .single
          .map((e) => e.date),
      [DateTime(2027, 1, 2)],
    );
    card(s, now);
    final day = s.dashboard();
    same('$hour: today', day.day, today);
    same(
      '$hour: today is off',
      s.board().signals.values.single.pace!.restToday,
      true,
    );

    // Before the day start it is still yesterday — here a plain Thursday
    // whose Wednesday is off.
    final (t, _) = at(now);
    t.settings.dayStartMinutes = 5 * 60;
    t.addRestDays(DateTime(2026, 12, 23));
    card(t, now);
    same(
      '$hour: the working day before the day start',
      t.board().signals.values.single.pace!.restToday,
      hour < 5,
    );

    // The example catalogue is laid around the user's today.
    final (x, _) = at(now);
    fillSample(x, now.toUtc(), lang: LanguageChoice.en, timer: false);
    same(
      '$hour: the example\'s first event is tomorrow',
      x
          .events(from: today, to: DateTime(2027, 2))
          .values
          .expand((e) => e)
          .map((e) => e.date)
          .reduce((a, b) => a.isBefore(b) ? a : b),
      DateTime(2026, 12, 25),
    );
  }

  // The days the clocks change (America: 2027-03-14 and 11-07; Europe:
  // 03-28 and 10-31). Elsewhere these are plain days, and hold as well.
  for (final d in [
    DateTime(2027, 3, 14),
    DateTime(2027, 11, 7),
    DateTime(2027, 3, 28),
    DateTime(2027, 10, 31),
  ]) {
    final start = workDayStart(d, 5 * 60);
    same(
      'a working day begins at 5 on the clock',
      start,
      DateTime(d.year, d.month, d.day, 5),
    );
    same(
      '5:30 is that day',
      workDayOf(DateTime(d.year, d.month, d.day, 5, 30), 5 * 60),
      d,
    );
    same(
      '4:30 is the day before',
      workDayOf(DateTime(d.year, d.month, d.day, 4, 30), 5 * 60),
      DateTime(d.year, d.month, d.day - 1),
    );
    final before = DateTime(d.year, d.month, d.day - 3, 22, 15);
    same(
      'a hand-in moved there keeps its time',
      movedToWorkDay(before.toUtc(), d, 5 * 60),
      DateTime(d.year, d.month, d.day, 22, 15),
    );
    final late = DateTime(d.year, d.month, d.day - 3, 4, 15);
    same(
      'a late one stays late that night',
      movedToWorkDay(late.toUtc(), d, 5 * 60),
      DateTime(d.year, d.month, d.day + 1, 4, 15),
    );
    same(
      'ten days across it',
      daysBetween(
        DateTime(d.year, d.month, d.day - 5),
        DateTime(d.year, d.month, d.day + 5),
      ),
      10,
    );

    // Statistics: the stretch before is as many days; no time is lost.
    final (s, timer) = at(DateTime(d.year, d.month, d.day + 9, 12));
    timer.addInterval(
      start: DateTime(d.year, d.month, d.day, 0),
      stop: DateTime(d.year, d.month, d.day, 6),
    );
    final slept = DateTime(
      d.year,
      d.month,
      d.day,
      6,
    ).difference(DateTime(d.year, d.month, d.day));
    final from = DateTime(d.year, d.month, d.day - 5);
    final to = DateTime(d.year, d.month, d.day + 5);
    final stats = s.stats(from: from, to: to);
    same(
      'the ten days before',
      stats.previous!.from,
      DateTime(d.year, d.month, d.day - 15),
    );
    same('all of the time', stats.total.worked, slept);
    same(
      'and on its day',
      s
          .workTime(from: from, to: to)
          .days
          .where((x) => x.total > Duration.zero)
          .map((x) => (x.day, x.total)),
      [(d, slept)],
    );
  }
  stdout.writeln('checked $_checked');
}
