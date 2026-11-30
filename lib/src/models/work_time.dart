/// Timer time by work day (유저 2026-11-30: the statistics tab's 「작업
/// 시간」 card): how long was worked each day, split by stage, by work or
/// by client, and one day's stretches.
library;

import 'catalogue.dart';

/// What a day's time is split by.
enum WorkTimeBy { stage, work, client }

/// One part of a split: a stage (by name), a work or a client.
///
/// [id] is `stage:<name>`, `work:<id>`, `client:<id>`; [WorkTimeKey.none]
/// (`none`) holds time on no task — and, by client, work with no client.
class WorkTimeKey {
  const WorkTimeKey(
    this.id,
    this.label, {
    this.color,
    this.total = Duration.zero,
  });

  static const none = 'none';

  final String id;

  /// The stage's stored name, the work's title or the client's name;
  /// empty for [none] (the view names it).
  final String label;

  /// The client's colour (ARGB) for a client; for a work its own colour,
  /// else its client's (유저 2026-11-30); null otherwise — the view assigns
  /// one.
  final int? color;

  /// Its time over the whole range.
  final Duration total;
}

/// What a day is besides a working day — the charts' rule (`DayKind`
/// there): the user's own day off wins over a public holiday, a holiday
/// over a rest weekday.
enum WorkDayKind { plain, rest, off, holiday }

/// One work day (a local date; it runs from the day-start setting to the
/// next day's) and its time in each split, by [WorkTimeKey.id].
class WorkTimeDay {
  WorkTimeDay(this.day, {this.kind = WorkDayKind.plain, this.holiday});

  final DateTime day;

  /// A rest weekday, a day off or a public holiday (when the document
  /// shows holidays), with the holiday's name.
  final WorkDayKind kind;
  final String? holiday;
  Duration total = Duration.zero;
  final Map<WorkTimeBy, Map<String, Duration>> _by = {
    for (final b in WorkTimeBy.values) b: {},
  };

  /// The day's time by [by]'s keys; keys without time are absent.
  Map<String, Duration> split(WorkTimeBy by) => _by[by]!;
}

/// Timer time for the work days `[from, to)`: every day of the range (in
/// order, empty ones too), and each split's keys, most time first.
class WorkTime {
  WorkTime({
    required this.from,
    required this.to,
    required this.days,
    required this.allKeys,
    required this.goal,
  });

  final DateTime from;
  final DateTime to;
  final List<WorkTimeDay> days;

  /// Each split's keys ([keys]).
  final Map<WorkTimeBy, List<WorkTimeKey>> allKeys;

  /// The daily goal setting, if any.
  final Duration? goal;

  List<WorkTimeKey> keys(WorkTimeBy by) => allKeys[by]!;

  /// [day]'s parts by [by], in the order of [keys] (most time over the
  /// range first — a stacked bar keeps its order from day to day), each
  /// with its key (name, colour) and the day's time.
  List<({WorkTimeKey key, Duration worked})> parts(
    WorkTimeDay day,
    WorkTimeBy by,
  ) {
    final split = day.split(by);
    return [
      for (final k in keys(by))
        if (split[k.id] case final worked?) (key: k, worked: worked),
    ];
  }

  Duration get total => days.fold(Duration.zero, (a, d) => a + d.total);
}

/// One timer stretch inside a work day, clipped to it, with what it was
/// on (all null for time on no task).
class WorkStretch {
  const WorkStretch({
    required this.start,
    required this.end,
    required this.running,
    this.taskId,
    this.card,
    this.unitLabel,
    this.stageName,
    this.workId,
    this.workTitle,
    this.episodeNumber,
    this.clientId,
    this.clientName,
    this.workColor,
    this.clientColor,
  });

  final DateTime start;
  final DateTime end;

  /// The timer is still running: [end] is now.
  final bool running;
  final int? taskId;

  /// The card's key (`PartGroup.key`).
  final String? card;

  /// The cut as shown (`S1 C012`) or the item's label.
  final String? unitLabel;
  final String? stageName;
  final int? workId;
  final String? workTitle;

  /// As shown (`#07`).
  final String? episodeNumber;
  final int? clientId;
  final String? clientName;
  final int? workColor;
  final int? clientColor;

  Duration get length => end.difference(start);
}

/// One work day in full: its stretches oldest first (for a band from
/// [start] over 24 hours) and the time per card, most first.
class WorkDayDetail {
  const WorkDayDetail({
    required this.day,
    required this.start,
    required this.end,
    required this.stretches,
    required this.cards,
  });

  /// The work day (local date) and the instants it runs between.
  final DateTime day;
  final DateTime start;
  final DateTime end;
  final List<WorkStretch> stretches;

  /// Per card: its time and the first of its stretches (for the names).
  /// Time on no task comes last, `card` null.
  final List<({String? card, Duration worked, WorkStretch first})> cards;

  Duration get total => stretches.fold(Duration.zero, (a, s) => a + s.length);
}

/// The pieces of `[start, end)` by work day (days turn [dayStartMinutes]
/// past midnight): each with its day (local date).
Iterable<({DateTime day, DateTime start, DateTime end})> splitByWorkDay(
  DateTime start,
  DateTime end,
  int dayStartMinutes,
) sync* {
  var t = start;
  while (t.isBefore(end)) {
    final range = dayRange(t, dayStartMinutes);
    final stop = range.end.isBefore(end) ? range.end : end;
    final d = range.start;
    yield (day: DateTime(d.year, d.month, d.day), start: t, end: stop);
    t = stop;
  }
}
