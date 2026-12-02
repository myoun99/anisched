import 'package:anisched/src/models/work_time.dart';
import 'package:anisched/src/services/device_settings.dart';
import 'package:anisched/src/services/sample_data.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/sample_catalogue.dart';

/// The example catalogue has two weeks of timer records (유저 2026-11-30:
/// the 「작업 시간」 card showed 0 minutes there).
void main() {
  for (final dayStart in [0, 5 * 60]) {
    test('two weeks of mixed work time, day start $dayStart', () {
      final now = DateTime(2026, 11, 30, 14);
      final store = sampleCatalogue(now, timer: true);
      addTearDown(store.db.close);
      store.settings.dayStartMinutes = dayStart;
      final t = store.workTime(
        from: DateTime(2026, 11, 16),
        to: DateTime(2026, 12),
      );
      expect(t.total, greaterThan(const Duration(hours: 30)));
      final worked = t.days.where((d) => d.total > Duration.zero).toList();
      expect(worked.length, greaterThanOrEqualTo(12));
      expect(
        worked.every((d) => d.total < const Duration(hours: 12)),
        isTrue,
        reason: 'days a person could have worked',
      );
      // Stages, works and clients are mixed.
      expect(t.keys(WorkTimeBy.stage).length, greaterThanOrEqualTo(4));
      expect(t.keys(WorkTimeBy.work).length, greaterThanOrEqualTo(4));
      expect(
        t.keys(WorkTimeBy.client).where((k) => k.id != WorkTimeKey.none),
        hasLength(3),
      );
      expect(
        t.keys(WorkTimeBy.stage).map((k) => k.id),
        contains(WorkTimeKey.none),
        reason: 'a little time on no task',
      );
      // One day off, without work.
      final off = t.days.where((d) => d.kind == WorkDayKind.off).toList();
      expect(off.map((d) => (d.day, d.total)), [
        (DateTime(2026, 11, 25), Duration.zero),
      ]);
      // Nothing today: the running day starts empty.
      expect(store.workDay(day: now).total, Duration.zero);
      expect(store.dashboard().workedToday, Duration.zero);
      expect(
        t.total,
        store
            .stats(from: DateTime(2026, 11, 16), to: DateTime(2026, 12))
            .total
            .worked,
      );
    });
  }

  test('one stretch runs over the day start and is split between the days', () {
    final now = DateTime(2026, 11, 30, 14);
    final store = sampleCatalogue(now, timer: true);
    addTearDown(store.db.close);
    // 22:00 on the 26th to 01:00 on the 27th (days turn at midnight).
    final before = store.workDay(day: DateTime(2026, 11, 26, 12));
    final after = store.workDay(day: DateTime(2026, 11, 27, 12));
    expect(before.stretches.last.end, DateTime(2026, 11, 27).toUtc());
    expect(before.stretches.last.length, const Duration(hours: 2));
    expect(after.stretches.first.start, DateTime(2026, 11, 27).toUtc());
    expect(after.stretches.first.length, const Duration(hours: 1));
    expect(after.stretches.first.taskId, before.stretches.last.taskId);
  });

  test('filled into a document that has time there already: its record '
      'stays, the rest is added', () {
    final now = DateTime(2026, 11, 30, 14);
    final store = sampleCatalogue(now, timer: true);
    addTearDown(store.db.close);
    final from = DateTime(2026, 11, 16);
    final once = store.workTime(from: from, to: DateTime(2026, 12)).total;
    // A second example, a week later: half of its days are taken.
    fillSample(
      store,
      now.add(const Duration(days: 7)),
      lang: LanguageChoice.ko,
    );
    final twice = store.workTime(from: from, to: DateTime(2026, 12, 8)).total;
    expect(twice, greaterThan(once));
    expect(twice, lessThan(once * 2));
  });
}
