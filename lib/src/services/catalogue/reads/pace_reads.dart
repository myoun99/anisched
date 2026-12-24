import 'package:meta/meta.dart';

import '../../../models/catalogue.dart';
import '../../../models/progress.dart';
import '../unit_sql.dart';
import '../values.dart';
import 'event_reads.dart';
import 'task_reads.dart';

/// How fast cuts go out — the usual pace per stage name — and what that
/// says of each card: its deadline and plan signals and the pace it needs.
mixin PaceReads on EventReads, TaskReads {
  /// The usual pace per stage name: cuts handed over (submitted) in the
  /// last [days] days up to today, divided
  /// by the working days in that window. Stages of every work with the
  /// same name pool together ("LO" in two works is one LO speed).
  List<UsualPace> usualPaces({int? days}) {
    days ??= settings.recentPaceDays;
    final now = clock();
    final today = dayRange(now, settings.dayStartMinutes);
    final from = workDayStart(
      DateTime(
        today.start.year,
        today.start.month,
        today.start.day - (days - 1),
      ),
      settings.dayStartMinutes,
    );
    final workDays = workDaysBetween(
      from,
      today.start,
      restWeekdays: settings.restWeekdays,
      daysOff: daysOff(from: from),
      isHoliday: restHoliday(),
    );
    return [
      for (final r in db.select(
        '''
SELECT s.name AS stage_name, COUNT(DISTINCT ${unitKeySql('t', 'c')}) AS cuts
FROM live_tasks t JOIN work_stages s ON s.id = t.stage_id
LEFT JOIN cuts c ON c.id = t.cut_id
WHERE t.handed_off_at IS NULL
  AND t.submitted_at >= ?
  AND t.submitted_at < ?
GROUP BY s.name ORDER BY s.name;''',
        [msOf(from), msOf(today.end)],
      ))
        UsualPace(
          stageName: r['stage_name'] as String,
          cuts: r['cuts'] as int,
          workDays: workDays,
        ),
    ];
  }

  /// Each stage name's recent average (the last
  /// [SettingsStore.recentPaceDays] days) and overall average (from its
  /// first handed-over cut to today), both in cuts per working day.
  List<StagePace> stagePaces() {
    final recent = {for (final u in usualPaces()) u.stageName: u};
    final now = clock();
    final today = dayRange(now, settings.dayStartMinutes);
    final rest = settings.restWeekdays;
    final off = daysOff();
    final holiday = restHoliday();
    final overall = <String, UsualPace>{};
    for (final r in db.select(
      '''
SELECT s.name AS stage_name, COUNT(DISTINCT ${unitKeySql('t', 'c')}) AS cuts,
       MIN(t.submitted_at) AS first_at
FROM live_tasks t JOIN work_stages s ON s.id = t.stage_id
LEFT JOIN cuts c ON c.id = t.cut_id
WHERE t.handed_off_at IS NULL
  AND t.submitted_at IS NOT NULL
  AND t.submitted_at < ?
GROUP BY s.name;''',
      [msOf(today.end)],
    )) {
      final first = dayRange(
        utcOf(r['first_at'] as int),
        settings.dayStartMinutes,
      ).start;
      final name = r['stage_name'] as String;
      overall[name] = UsualPace(
        stageName: name,
        cuts: r['cuts'] as int,
        workDays: workDaysBetween(
          first,
          today.start,
          restWeekdays: rest,
          daysOff: off,
          isHoliday: holiday,
        ),
      );
    }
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

  /// Recent cuts per working day by stage name (null without working
  /// days), the speed the plan signal compares against.
  Map<String, double?> _recentPerDay() => {
    for (final u in usualPaces()) u.stageName: u.perDay,
  };

  /// The deadline and plan signals and needed pace of every group in
  /// [partGroups], by group key.
  Map<String, GroupSignals> signals({bool includeDone = false}) =>
      signalsOf(partGroups(includeDone: includeDone), clock());

  /// [_signals] for each of [groups] as of [now], by group key.
  @protected
  Map<String, GroupSignals> signalsOf(List<PartGroup> groups, DateTime now) {
    final dayStart = settings.dayStartMinutes;
    final rest = settings.restWeekdays;
    final off = daysOff(from: now);
    final holiday = restHoliday();
    final paceEnd = settings.paceEnd;
    final recent = _recentPerDay();
    return {
      for (final g in groups)
        g.key: _signals(g, now, dayStart, rest, off, holiday, paceEnd, recent),
    };
  }

  static GroupSignals _signals(
    PartGroup g,
    DateTime now,
    int dayStart,
    Set<int> rest,
    List<DaysOff> off,
    bool Function(DateTime)? holiday,
    PaceEnd paceEnd,
    Map<String, double?> recent,
  ) {
    final pace = paceFor(
      g,
      now,
      dayStartMinutes: dayStart,
      restWeekdays: rest,
      daysOff: off,
      isHoliday: holiday,
      endAt: paceEnd,
    );
    return GroupSignals(
      due: dueSignal(g, now: now, dayStartMinutes: dayStart),
      plan: planSignal(
        g,
        now: now,
        dayStartMinutes: dayStart,
        pace: pace,
        recentPerDay: recent[g.stageName],
      ),
      pace: pace,
    );
  }
}
