/// Where a card goes on the work chart when the user lets the app put it
/// there (유저 2026-12-24: 「예정에 놓기」 — the strip's tap, 「모두 놓기」
/// and the card's 「마감에 맞춰 놓기」 are this one rule). Pure Dart.
library;

import 'lanes.dart';
import 'work_day.dart';

/// A stretch of whole days, both ends included ([dateOf] dates), and the
/// lane it has room on; null: none has, it goes to the overflow rows.
typedef AutoPlan = ({DateTime start, DateTime end, int? lane});

/// How many working days [remaining] cuts take at [perDay] a day; null
/// without a usual speed to go by.
int? daysNeeded(int remaining, double? perDay) {
  if (perDay == null || perDay <= 0) return null;
  // A speed is cuts over days: 3 / (3 / 15) must be 15 days, not a hair
  // more and so 16.
  final days = (remaining / perDay - 1e-9).ceil();
  return days < 1 ? 1 : days;
}

/// The stretch for a card, as of [today], beside [bars] (each lane's).
///
/// How long: [days] working days (those [off] skipped, not counted). To
/// end on the deadline [due] — on the last working day up to it — and
/// never start before today. Without a usual speed ([days] null): from
/// [kickoff], or today when it is past or unset, to the deadline. With no
/// deadline, or one past: from today on, a single day without a speed.
///
/// Where: the first lane free on all of those days. When none is, with a
/// deadline ahead: the latest stretch of as many working days that some
/// lane has free, not past it nor before today — failing that too, the
/// first stretch, on no lane, which tells the user it does not fit. With
/// none ahead there is nothing to be late for: the first stretch from
/// today on that a lane has free.
AutoPlan autoPlan({
  required DateTime today,
  required int? days,
  required DateTime? due,
  required DateTime? kickoff,
  required bool Function(DateTime day) off,
  required List<List<Span>> bars,
}) {
  today = dateOf(today);
  int? laneFor(DateTime start, DateTime end) {
    // A bar is made of instants: these dates at the user's midnight.
    final here = Span('', startOfDay(start), startOfDay(end));
    for (final (lane, there) in bars.indexed) {
      if (!there.any((b) => Span.share(b, here))) return lane;
    }
    return null;
  }

  if (due == null || dateOf(due).isBefore(today)) {
    var start = _workingFrom(today, off);
    while (true) {
      final end = _workingOn(start, (days ?? 1) - 1, off);
      final lane = laneFor(start, end);
      // Past every bar a lane has room, so with a lane this ends.
      if (lane != null || bars.isEmpty) {
        return (start: start, end: end, lane: lane);
      }
      start = _workingFrom(_next(start), off);
    }
  }

  final last = dateOf(due);
  // The working days there are, today to the deadline: the only ones a
  // stretch can start or end on. None: the days off themselves.
  var open = [
    for (var d = today; !d.isAfter(last); d = _next(d))
      if (!off(d)) d,
  ];
  if (open.isEmpty) {
    open = [for (var d = today; !d.isAfter(last); d = _next(d)) d];
  }
  final DateTime start;
  final DateTime end;
  final int length;
  if (days != null) {
    length = days < open.length ? days : open.length;
    start = open[open.length - length];
    end = open.last;
  } else {
    final from = kickoff == null ? today : dateOf(kickoff);
    start = from.isBefore(today) ? today : (from.isAfter(last) ? last : from);
    end = last;
    final inside = open.where((d) => !d.isBefore(start)).length;
    length = inside < 1 ? 1 : inside;
  }
  if (laneFor(start, end) case final lane?) {
    return (start: start, end: end, lane: lane);
  }
  for (var to = open.length - 1; to >= length - 1; to--) {
    final (a, b) = (open[to - length + 1], open[to]);
    if (laneFor(a, b) case final lane?) return (start: a, end: b, lane: lane);
  }
  return (start: start, end: end, lane: null);
}

DateTime _next(DateTime d) => d.add(const Duration(days: 1));

/// How far ahead a working day is looked for: a year with none means the
/// user marked every day off, and then days off are as good as any.
const _horizon = 366;

DateTime _workingFrom(DateTime from, bool Function(DateTime) off) {
  var d = from;
  for (var i = 0; i < _horizon; i++, d = _next(d)) {
    if (!off(d)) return d;
  }
  return from;
}

/// The working day [n] working days after [from].
DateTime _workingOn(DateTime from, int n, bool Function(DateTime) off) {
  var d = from;
  for (var i = 0; i < n; i++) {
    d = _workingFrom(_next(d), off);
  }
  return d;
}
