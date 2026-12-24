/// Cuts per day: what a card needs of the days left, the days not worked,
/// and what the user usually makes. Pure Dart.
library;

import 'catalogue.dart';
import 'task_rows.dart';

/// Which end a pace counts down to.
enum PaceEnd {
  /// The user's planned finish, falling back to the deadline.
  plan('plan'),

  /// The production deadline.
  due('due');

  const PaceEnd(this.dbName);

  final String dbName;

  static PaceEnd fromDb(String s) => values.firstWhere((v) => v.dbName == s);
}

/// How fast a group must go: [remaining] open cuts over [workDays] working
/// days, from today (or the planned start, if later) to the end day
/// inclusive, skipping rest weekdays.
class Pace {
  const Pace({
    required this.remaining,
    required this.workDays,
    required this.startsLater,
    required this.end,
    this.restToday = false,
    this.outsidePlan = false,
  });

  /// Cuts not yet handed over (received, in progress, retake).
  final int remaining;

  /// Working days left, today and the end day included. 0 when the end
  /// day has passed or every day left is a rest day.
  final int workDays;

  /// True when the planned start is after today.
  final bool startsLater;

  /// The end the pace counts to.
  final DateTime end;

  /// True when today is a rest weekday or a day off.
  final bool restToday;

  /// True when today falls between the plan's spans (유저 2026-11-29): a
  /// later span is still to come, so today asks nothing.
  final bool outsidePlan;

  /// Cuts per working day, or null when no working day is left.
  double? get perDay => workDays == 0 ? null : remaining / workDays;

  /// True when cuts remain and no working day is left.
  bool get behind => remaining > 0 && workDays == 0;

  /// What today asks for: the per-day pace; 0 before the planned start or
  /// on a rest day; everything left once no working day remains.
  double get today => startsLater || restToday || outsidePlan
      ? 0
      : (perDay ?? remaining.toDouble());
}

/// A run of calendar days off, both ends included. Dates are compared by
/// their year, month and day only.
class DaysOff {
  DaysOff(DateTime start, [DateTime? end])
    : start = _date(start),
      end = _date(end ?? start) {
    if (this.end.isBefore(this.start)) {
      throw ArgumentError('Days off cannot end before they start.');
    }
  }

  final DateTime start;
  final DateTime end;

  bool contains(DateTime date) {
    final d = _date(date);
    return !d.isBefore(start) && !d.isAfter(end);
  }

  static DateTime _date(DateTime t) => DateTime.utc(t.year, t.month, t.day);
}

/// Whether the (local) date [d] is a day off — the one judgment for every
/// count of working days: a rest weekday ([DateTime.weekday], 1 = Monday
/// … 7 = Sunday), a day in [daysOff], or a public holiday when
/// [isHoliday] is given (the user chose to rest on holidays).
bool isRestDay(
  DateTime d, {
  Set<int> restWeekdays = const {},
  Iterable<DaysOff> daysOff = const [],
  bool Function(DateTime date)? isHoliday,
}) =>
    restWeekdays.contains(d.weekday) ||
    daysOff.any((r) => r.contains(d)) ||
    (isHoliday?.call(d) ?? false);

/// The pace for [group] as of [now], or null when it has no end date.
/// Days count from the planned start (else the production kickoff) if
/// later than today, to the planned end (else the deadline) — or always
/// to the deadline with [PaceEnd.due].
/// Days off ([isRestDay]) are skipped when counting days.
/// With plan spans ([PartGroup.planSpans], 유저 2026-11-29) and
/// [PaceEnd.plan], the days are those left in every span: today asks
/// nothing outside them ([Pace.outsidePlan]) until the last has passed.
Pace? paceFor(
  PartGroup group,
  DateTime now, {
  int dayStartMinutes = 0,
  Set<int> restWeekdays = const {},
  Iterable<DaysOff> daysOff = const [],
  bool Function(DateTime date)? isHoliday,
  PaceEnd endAt = PaceEnd.plan,
}) {
  bool off(DateTime d) => isRestDay(
    d,
    restWeekdays: restWeekdays,
    daysOff: daysOff,
    isHoliday: isHoliday,
  );

  DateTime dateOf(DateTime t) {
    final d = dayRange(t, dayStartMinutes).start;
    return DateTime.utc(d.year, d.month, d.day);
  }

  final today = dateOf(now);
  final remaining = unitCount(group.tasks.where((t) => t.status.isOpen));

  // The plan's spans (유저 2026-11-29).
  final spans = endAt == PaceEnd.plan ? group.planSpans : const <PlanSpan>[];
  if (spans.isNotEmpty) {
    return _spanPace(spans, remaining, today, dateOf, off);
  }

  final endTime = switch (endAt) {
    PaceEnd.plan => group.planEndAt ?? group.dueAt,
    PaceEnd.due => group.dueAt,
  };
  if (endTime == null) return null;
  // The user's own start; without one, when production work began.
  final planStart = group.planStartAt ?? group.kickoffAt;
  final startsLater = planStart != null && dateOf(planStart).isAfter(today);
  final from = startsLater ? dateOf(planStart) : today;
  final to = dateOf(endTime);
  var workDays = 0;
  for (var d = from; !d.isAfter(to); d = d.add(const Duration(days: 1))) {
    if (!off(d)) workDays++;
  }
  return Pace(
    remaining: remaining,
    workDays: workDays,
    startsLater: startsLater,
    end: endTime,
    restToday: off(today),
  );
}

/// [paceFor] over plan spans: the working days left in all of them, a day
/// in two overlapping spans counted once; between spans today asks
/// nothing ([Pace.outsidePlan]).
Pace _spanPace(
  List<PlanSpan> spans,
  int remaining,
  DateTime today,
  DateTime Function(DateTime t) dateOf,
  bool Function(DateTime d) off,
) {
  final days = <DateTime>{};
  var inToday = false;
  DateTime? first;
  var last = spans.first.end;
  for (final s in spans) {
    final from = dateOf(s.start);
    final to = dateOf(s.end);
    if (first == null || from.isBefore(first)) first = from;
    if (s.end.isAfter(last)) last = s.end;
    if (!today.isBefore(from) && !today.isAfter(to)) inToday = true;
    for (
      var d = from.isBefore(today) ? today : from;
      !d.isAfter(to);
      d = d.add(const Duration(days: 1))
    ) {
      if (!off(d)) days.add(d);
    }
  }
  return Pace(
    remaining: remaining,
    workDays: days.length,
    startsLater: first!.isAfter(today),
    end: last,
    restToday: off(today),
    outsidePlan: !inToday && days.isNotEmpty,
  );
}

/// The user's usual speed for one stage name (LO, 원화 …): cuts handed over
/// in the recent window divided by the working days in it.
class UsualPace {
  const UsualPace({
    required this.stageName,
    required this.cuts,
    required this.workDays,
  });

  final String stageName;
  final int cuts;
  final int workDays;

  /// Cuts per working day, or null with no working day in the window.
  double? get perDay => workDays == 0 ? null : cuts / workDays;
}

/// How a needed pace compares with the usual one.
enum PaceLevel {
  /// No usual pace to compare with (no history yet).
  unknown,

  /// At or below the usual pace.
  ok,

  /// Above the usual pace (yellow).
  tight,

  /// Above 1.5 × the usual pace (red).
  over,
}

/// Compares a [needed] cuts-per-day with the [usual] one: above usual is
/// [PaceLevel.tight], above 1.5 × usual is [PaceLevel.over]. Behind
/// (no working day left with cuts remaining) is always over.
PaceLevel paceLevel(Pace pace, double? usual) {
  if (pace.behind) return PaceLevel.over;
  final needed = pace.perDay;
  if (needed == null || pace.remaining == 0) return PaceLevel.ok;
  if (usual == null || usual <= 0) return PaceLevel.unknown;
  if (needed > usual * 1.5) return PaceLevel.over;
  if (needed > usual) return PaceLevel.tight;
  return PaceLevel.ok;
}

/// Working days in local `[from, to]` (both dates included), skipping
/// days off ([isRestDay]).
int workDaysBetween(
  DateTime from,
  DateTime to, {
  Set<int> restWeekdays = const {},
  Iterable<DaysOff> daysOff = const [],
  bool Function(DateTime date)? isHoliday,
}) {
  var n = 0;
  for (
    var d = DateTime.utc(from.year, from.month, from.day);
    !d.isAfter(DateTime.utc(to.year, to.month, to.day));
    d = d.add(const Duration(days: 1))
  ) {
    if (!isRestDay(
      d,
      restWeekdays: restWeekdays,
      daysOff: daysOff,
      isHoliday: isHoliday,
    )) {
      n++;
    }
  }
  return n;
}

/// A stage's speeds: recent (the last weeks, a setting) and overall
/// (since its first handed-over cut).
class StagePace {
  const StagePace({
    required this.stageName,
    required this.recent,
    required this.overall,
  });

  final String stageName;
  final UsualPace recent;
  final UsualPace overall;
}
