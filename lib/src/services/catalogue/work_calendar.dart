import '../../models/progress.dart';

/// Which days the user works, as the settings, the days off and the
/// holidays say: read once, asked for every card and stage of a view.
class WorkCalendar {
  const WorkCalendar({
    required this.dayStartMinutes,
    required this.restWeekdays,
    required this.daysOff,
    required this.isHoliday,
  });

  final int dayStartMinutes;
  final Set<int> restWeekdays;
  final List<DaysOff> daysOff;

  /// The public-holiday test when the user rests on holidays, else null.
  final bool Function(DateTime date)? isHoliday;

  /// The working day [t] falls on.
  DateTime dayOf(DateTime t) => workDayOf(t, dayStartMinutes);

  /// Whether the user does not work on [day] (a date).
  bool isOff(DateTime day) => isRestDay(
    day,
    restWeekdays: restWeekdays,
    daysOff: daysOff,
    isHoliday: isHoliday,
  );

  /// The days worked from [from] to [to], both counted.
  int workDays(DateTime from, DateTime to) => workDaysBetween(
    from,
    to,
    restWeekdays: restWeekdays,
    daysOff: daysOff,
    isHoliday: isHoliday,
  );

  /// The pace [group] needs as of [now], counted to [endAt].
  Pace? paceOf(PartGroup group, DateTime now, {PaceEnd endAt = PaceEnd.plan}) =>
      paceFor(
        group,
        now,
        dayStartMinutes: dayStartMinutes,
        restWeekdays: restWeekdays,
        daysOff: daysOff,
        isHoliday: isHoliday,
        endAt: endAt,
      );
}
