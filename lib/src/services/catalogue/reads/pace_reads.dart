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
  List<StagePace> stagePaces() => pacesNow().values.toList();

  /// [stagePaces] by stage name, in name order: read once for a view that
  /// needs both them and the signals.
  @protected
  Map<String, StagePace> pacesNow() {
    final calendar = workCalendar();
    final dayStart = calendar.dayStartMinutes;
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
    // Working days in the recent window: the same for every stage. With
    // no cut handed over in it there is no pace to count them for.
    final counts = _handedOver(from, today.end);
    final recentDays = counts.any((s) => s.recent > 0)
        ? calendar.workDays(from, today.start)
        : 0;
    return {
      for (final s in counts)
        s.stageName: StagePace(
          stageName: s.stageName,
          recent: UsualPace(
            stageName: s.stageName,
            cuts: s.recent,
            workDays: recentDays,
          ),
          overall: UsualPace(
            stageName: s.stageName,
            cuts: s.cuts,
            workDays: calendar.workDays(calendar.dayOf(s.first), today.start),
          ),
        ),
    };
  }

  /// The cuts handed over before [until] by stage name: all of them, those
  /// since [from], and when the first was. Stages of every work with the
  /// same name pool together ("LO" in two works is one LO speed).
  List<({String stageName, int cuts, int recent, DateTime first})> _handedOver(
    DateTime from,
    DateTime until,
  ) => [
    for (final r in db.select(
      '''
WITH handed AS MATERIALIZED (
  SELECT s.name AS stage_name, ${unitKeySql('t', 'c')} AS unit, t.submitted_at
  FROM live_tasks t JOIN work_stages s ON s.id = t.stage_id
  LEFT JOIN cuts c ON c.id = t.cut_id
  WHERE t.handed_off_at IS NULL AND t.submitted_at < ?2
)
SELECT stage_name, COUNT(DISTINCT unit) AS cuts,
       COUNT(DISTINCT CASE WHEN submitted_at >= ?1 THEN unit END) AS recent,
       MIN(submitted_at) AS first_at
FROM handed GROUP BY stage_name ORDER BY stage_name;''',
      [msOf(from), msOf(until)],
    ))
      (
        stageName: r['stage_name'] as String,
        cuts: r['cuts'] as int,
        recent: r['recent'] as int,
        first: utcOf(r['first_at'] as int),
      ),
  ];

  /// The deadline and plan signals and needed pace of each of [groups] as
  /// of [now], by group key; [paces] are [pacesNow]'s.
  @protected
  Map<String, GroupSignals> signalsOf(
    List<PartGroup> groups,
    DateTime now,
    Map<String, StagePace> paces,
  ) {
    // From the working day, not the date: before the day start it is
    // still yesterday, a day off or not.
    final calendar = workCalendar(
      from: workDayOf(now, settings.dayStartMinutes),
    );
    final dayStart = calendar.dayStartMinutes;
    final paceEnd = settings.paceEnd;
    GroupSignals signals(PartGroup g) {
      final pace = calendar.paceOf(g, now, endAt: paceEnd);
      return GroupSignals(
        due: dueSignal(g, now: now, dayStartMinutes: dayStart),
        plan: planSignal(
          g,
          now: now,
          dayStartMinutes: dayStart,
          pace: pace,
          recentPerDay: recentPerDay(paces, g),
        ),
        pace: pace,
      );
    }

    return {for (final g in groups) g.key: signals(g)};
  }

  /// The usual speed the signals and the plan go by for [g]'s stage: the
  /// recent one. Null with no cut of it handed over lately.
  @protected
  static double? recentPerDay(Map<String, StagePace> paces, PartGroup g) {
    final recent = paces[g.stageName]?.recent;
    return recent == null || recent.cuts == 0 ? null : recent.perDay;
  }
}
