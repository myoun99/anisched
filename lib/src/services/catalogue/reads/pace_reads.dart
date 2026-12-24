import 'package:meta/meta.dart';

import '../../../models/progress.dart';
import '../unit_sql.dart';
import '../values.dart';
import 'event_reads.dart';
import 'task_reads.dart';

/// How fast cuts go out — the usual pace per stage name — and what that
/// says of each card: its deadline and plan signals and the pace it needs.
mixin PaceReads on EventReads, TaskReads {
  /// Each stage name's recent average (the last
  /// [SettingsStore.recentPaceDays] days) and overall average (from its
  /// first handed-over cut to today), both in cuts per working day.
  List<StagePace> stagePaces() {
    final recent = recentPaces();
    final calendar = workCalendar();
    final today = dayRange(clock(), calendar.dayStartMinutes);
    final overall = {
      for (final s in _handedOver(until: today.end))
        s.stageName: UsualPace(
          stageName: s.stageName,
          cuts: s.cuts,
          workDays: calendar.workDays(calendar.dayOf(s.first), today.start),
        ),
    };
    return [
      for (final name in {...overall.keys, ...recent.keys}.toList()..sort())
        StagePace(
          stageName: name,
          recent:
              recent[name] ??
              UsualPace(
                stageName: name,
                cuts: 0,
                workDays: recent.values.firstOrNull?.workDays ?? 0,
              ),
          overall:
              overall[name] ?? UsualPace(stageName: name, cuts: 0, workDays: 0),
        ),
    ];
  }

  /// The usual pace by stage name: cuts handed over (submitted) in the
  /// last [SettingsStore.recentPaceDays] days up to today, divided by the
  /// working days in that window. Stages of every work with the same name
  /// pool together ("LO" in two works is one LO speed).
  @protected
  Map<String, UsualPace> recentPaces() {
    final dayStart = settings.dayStartMinutes;
    final today = dayRange(clock(), dayStart);
    final first = today.start;
    final from = workDayStart(
      DateTime(
        first.year,
        first.month,
        first.day - (settings.recentPaceDays - 1),
      ),
      dayStart,
    );
    final workDays = workCalendar(from: from).workDays(from, today.start);
    return {
      for (final s in _handedOver(from: from, until: today.end))
        s.stageName: UsualPace(
          stageName: s.stageName,
          cuts: s.cuts,
          workDays: workDays,
        ),
    };
  }

  /// The cuts handed over in `[from, until)` by stage name, and when the
  /// first of them was.
  List<({String stageName, int cuts, DateTime first})> _handedOver({
    DateTime? from,
    required DateTime until,
  }) => [
    for (final r in db.select(
      '''
SELECT s.name AS stage_name, COUNT(DISTINCT ${unitKeySql('t', 'c')}) AS cuts,
       MIN(t.submitted_at) AS first_at
FROM live_tasks t JOIN work_stages s ON s.id = t.stage_id
LEFT JOIN cuts c ON c.id = t.cut_id
WHERE t.handed_off_at IS NULL
  AND t.submitted_at >= ?
  AND t.submitted_at < ?
GROUP BY s.name ORDER BY s.name;''',
      // Without a start, from the first.
      [msOrNull(from) ?? 0, msOf(until)],
    ))
      (
        stageName: r['stage_name'] as String,
        cuts: r['cuts'] as int,
        first: utcOf(r['first_at'] as int),
      ),
  ];

  /// The deadline and plan signals and needed pace of each of [groups] as
  /// of [now], by group key.
  @protected
  Map<String, GroupSignals> signalsOf(List<PartGroup> groups, DateTime now) {
    // From the working day, not the date: before the day start it is
    // still yesterday, a day off or not.
    final calendar = workCalendar(
      from: workDayOf(now, settings.dayStartMinutes),
    );
    final dayStart = calendar.dayStartMinutes;
    final paceEnd = settings.paceEnd;
    // The speed the plan signal compares against.
    final recent = recentPaces();
    GroupSignals signals(PartGroup g) {
      final pace = calendar.paceOf(g, now, endAt: paceEnd);
      return GroupSignals(
        due: dueSignal(g, now: now, dayStartMinutes: dayStart),
        plan: planSignal(
          g,
          now: now,
          dayStartMinutes: dayStart,
          pace: pace,
          recentPerDay: recent[g.stageName]?.perDay,
        ),
        pace: pace,
      );
    }

    return {for (final g in groups) g.key: signals(g)};
  }
}
