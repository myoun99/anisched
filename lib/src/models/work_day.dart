/// The user's days: which date an instant falls on, where a working day
/// begins, and counting in days — the one place (ratchets hold it).
///
/// Two things are both a [DateTime] and are not the same: an instant (a
/// deadline, now), whose date depends on where the user is, and a date (a
/// day off, a day of a chart), which is its year, month and day and
/// nothing else. [calendarDay] turns the first into the second; a date is
/// never taken through a time zone ([dateOf]). Pure Dart.
library;

/// The date the instant [t] falls on for the user.
DateTime calendarDay(DateTime t) => dateOf(t.toLocal());

/// The date [d] names — its own year, month and day, whatever its zone —
/// as UTC midnight, so that days between dates are exact in every zone.
DateTime dateOf(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// When the working day named by the local date [day] begins: at the
/// clock time [dayStartMinutes] after midnight (0 = midnight) — also on
/// the day the clocks change, when that is not as many minutes later.
DateTime workDayStart(DateTime day, int dayStartMinutes) =>
    DateTime(day.year, day.month, day.day, 0, dayStartMinutes);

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

/// Whole calendar days from the date of [from] to the date of [to], both
/// instants.
int daysBetween(DateTime from, DateTime to) =>
    calendarDay(to).difference(calendarDay(from)).inDays;

/// Days from the working day of [now] to the working day [due] falls on,
/// with days starting [dayStartMinutes] after midnight. Negative = late.
int dueInDays(DateTime due, DateTime now, int dayStartMinutes) => daysBetween(
  dayRange(now, dayStartMinutes).start,
  dayRange(due, dayStartMinutes).start,
);

/// [at] moved to the working day [day] (a date), its clock time kept:
/// what a corrected hand-in date becomes. A late-night hand-in, after
/// midnight but before the day start, stays late that night.
DateTime movedToWorkDay(DateTime at, DateTime day, int dayStartMinutes) {
  final t = at.toLocal();
  final pastMidnight = daysBetween(workDayOf(at, dayStartMinutes), at);
  return DateTime(
    day.year,
    day.month,
    day.day + pastMidnight,
    t.hour,
    t.minute,
    t.second,
    t.millisecond,
  );
}

/// A picked day as a start (its midnight) and as an end or a deadline
/// (its last minute).
DateTime startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime endOfDay(DateTime d) => DateTime(d.year, d.month, d.day, 23, 59);

/// Whole days [start] to [end]; an end before the start ends on the
/// start's day. How every dragged or picked stretch is kept.
(DateTime, DateTime) wholeDays(DateTime start, DateTime end) {
  final a = startOfDay(start);
  return (a, endOfDay(end.isBefore(a) ? start : end));
}
