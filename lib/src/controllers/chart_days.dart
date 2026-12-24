import 'package:flutter/foundation.dart';

import '../models/progress.dart';

/// What a day is to the chart's background and header.
enum DayKind { plain, rest, off, holiday }

/// The days a chart marks: the usual rest weekdays, the user's own days
/// off and public holidays (by UTC midnight, with their names). One rule
/// for every chart's background and header: a day off wins over a
/// holiday, a holiday over a rest weekday.
@immutable
class ChartDays {
  const ChartDays({
    this.restWeekdays = const {DateTime.saturday, DateTime.sunday},
    this.daysOff = const [],
    this.holidays = const {},
    this.events = const [],
  });

  final Set<int> restWeekdays;
  final List<DaysOff> daysOff;
  final Map<DateTime, String> holidays;

  /// Events on no episode (the date ruler's): days off and the user's
  /// own dated notes, titled on the ruler.
  final List<EventRow> events;

  /// The ruler's events on [day].
  List<EventRow> eventsOn(DateTime day) => [
    for (final e in events)
      if (e.date.year == day.year &&
          e.date.month == day.month &&
          e.date.day == day.day)
        e,
  ];

  static DateTime _key(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  DayKind kindOf(DateTime day) {
    if (daysOff.any((o) => o.contains(day))) return DayKind.off;
    if (holidays.containsKey(_key(day))) return DayKind.holiday;
    if (restWeekdays.contains(day.weekday)) return DayKind.rest;
    return DayKind.plain;
  }

  /// The holiday's name on [day], if it is one.
  String? holidayName(DateTime day) => holidays[_key(day)];

  @override
  bool operator ==(Object other) =>
      other is ChartDays &&
      setEquals(other.restWeekdays, restWeekdays) &&
      listEquals(
        [for (final o in other.daysOff) (o.start, o.end)],
        [for (final o in daysOff) (o.start, o.end)],
      ) &&
      mapEquals(other.holidays, holidays) &&
      listEquals(other.events, events);

  @override
  int get hashCode =>
      Object.hash(restWeekdays.length, daysOff.length, holidays.length);
}
