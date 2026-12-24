/// Where a working day begins, and counting in days: the one place (a
/// ratchet holds it). Pure Dart.
library;

/// When the working day named by the local date [day] begins: days begin
/// [dayStartMinutes] after midnight (0 = midnight).
DateTime workDayStart(DateTime day, int dayStartMinutes) => DateTime(
  day.year,
  day.month,
  day.day,
).add(Duration(minutes: dayStartMinutes));

/// The working day (a local date) [t] belongs to: before the day start
/// it is still the day before.
DateTime workDayOf(DateTime t, int dayStartMinutes) {
  final local = t.toLocal();
  final midnight = DateTime(local.year, local.month, local.day);
  return local.isBefore(workDayStart(midnight, dayStartMinutes))
      ? DateTime(local.year, local.month, local.day - 1)
      : midnight;
}

/// The local `[start, end)` of the working day [date] falls on.
({DateTime start, DateTime end}) dayRange(DateTime date, int dayStartMinutes) {
  final day = workDayOf(date, dayStartMinutes);
  return (
    start: workDayStart(day, dayStartMinutes),
    end: workDayStart(
      DateTime(day.year, day.month, day.day + 1),
      dayStartMinutes,
    ),
  );
}

/// Whole calendar days from [from] to [to], by their local dates.
int daysBetween(DateTime from, DateTime to) {
  final a = from.toLocal();
  final b = to.toLocal();
  return DateTime.utc(
    b.year,
    b.month,
    b.day,
  ).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
}

/// Days from the working day of [now] to the working day [due] falls on,
/// with days starting [dayStartMinutes] after midnight. Negative = late.
int dueInDays(DateTime due, DateTime now, int dayStartMinutes) => daysBetween(
  dayRange(now, dayStartMinutes).start,
  dayRange(due, dayStartMinutes).start,
);

/// [at] moved to the working day [day] (a local date), its time within
/// its own working day kept: what a corrected hand-in date becomes. One
/// rule, so a late-night hand-in stays on the day it is moved to.
DateTime movedToWorkDay(DateTime at, DateTime day, int dayStartMinutes) {
  final into = at.difference(dayRange(at, dayStartMinutes).start);
  return workDayStart(
    DateTime(day.year, day.month, day.day),
    dayStartMinutes,
  ).add(into);
}
