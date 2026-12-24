import '../../../models/catalogue.dart';
import '../../../models/dashboard.dart';
import '../../../models/progress.dart';
import '../../../models/stats.dart';
import 'event_reads.dart';
import 'pace_reads.dart';
import 'stats_reads.dart';
import 'task_reads.dart';
import 'timer_reads.dart';

/// The "today" list and the dashboard tab (유저 2026-11-28).
mixin DashboardReads
    on TaskReads, PaceReads, StatsReads, TimerReads, EventReads {
  /// The "today" list: open groups that are due within [horizonDays] days
  /// (or late), in progress or in retake, or whose planned start has come.
  /// Nothing is hidden for a later planned start — such entries carry
  /// `beforePlan` so the view can dim them ("starts 12/7").
  /// Sorted by days left (no deadline last), then urgency.
  /// Each entry carries its [Pace]. `late` counts late open groups plus
  /// late open cuts whose own deadline overrides their part's.
  /// `cutsToday` sums what every open group asks of today — not only the
  /// listed ones — so overlapping parts add up.
  TodayView today({int horizonDays = 4}) {
    final now = clock();
    final groups = partGroups();
    return _todayOf(groups, signalsOf(groups, now), now, horizonDays);
  }

  /// [today] over [groups] with their [signals] as of [now].
  TodayView _todayOf(
    List<PartGroup> groups,
    Map<String, GroupSignals> signals,
    DateTime now,
    int horizonDays,
  ) {
    final dayStart = settings.dayStartMinutes;
    int? left(DateTime? due) =>
        due == null ? null : dueInDays(due, now, dayStart);

    var late = 0;
    var cutsToday = 0.0;
    final entries = <TodayEntry>[];
    for (final g in groups) {
      final status = g.status;
      final days = left(g.dueAt);
      if (status.isOpen && days != null && days < 0) late++;
      for (final t in g.tasks) {
        if (t.dueOverridden && t.isOpen) {
          final d = left(t.ownDueAt);
          if (d != null && d < 0) late++;
        }
      }
      final sig = signals[g.key]!;
      final pace = sig.pace;
      if (pace != null) cutsToday += pace.today;
      final due = days != null && days <= horizonDays;
      final active =
          status == TaskStatus.inProgress || status == TaskStatus.retake;
      final toStart = left(g.planStartAt);
      final planStarted = toStart != null && toStart <= 0;
      final beforePlan = toStart != null && toStart > 0;
      if (status.isOpen && (due || active || planStarted)) {
        entries.add(
          TodayEntry(
            group: g,
            dueInDays: days,
            pace: pace,
            beforePlan: beforePlan,
            planStarted: planStarted,
            due: sig.due,
            plan: sig.plan,
          ),
        );
      }
    }
    entries.sort((a, b) {
      final da = a.dueInDays;
      final dbb = b.dueInDays;
      if (da != dbb) {
        if (da == null) return 1;
        if (dbb == null) return -1;
        return da.compareTo(dbb);
      }
      return a.group.status.urgency.compareTo(b.group.status.urgency);
    });
    return TodayView(entries: entries, late: late, cutsToday: cutsToday);
  }

  /// The dashboard tab (유저 2026-11-28) in one read: the [today] list,
  /// today and this week as [stats] ranges (the week start setting), the
  /// open cards due within [dueWithinDays] days or late (at most
  /// [dueLimit], soonest first, each with its [signals] pace), events
  /// ([events], [cardEvents]) and [holidays] of today and tomorrow,
  /// retakes and [holding]'s waiting count.
  Dashboard dashboard({
    int horizonDays = 4,
    int dueWithinDays = 7,
    int dueLimit = 8,
  }) {
    final now = clock();
    final dayStart = settings.dayStartMinutes;
    final start = dayRange(now, dayStart).start;
    final day = DateTime(start.year, start.month, start.day);
    DateTime plus(int days) => DateTime(day.year, day.month, day.day + days);

    final groups = partGroups();
    final signals = signalsOf(groups, now);
    final today = _todayOf(groups, signals, now, horizonDays);

    final dueSoon = <DashboardDue>[];
    final retakeCards = <String>[];
    final retakeUnits = <String>{};
    for (final g in groups) {
      if (!g.status.isOpen) continue;
      final due = g.dueAt;
      final days = due == null ? null : dueInDays(due, now, dayStart);
      if (days != null && days <= dueWithinDays) {
        dueSoon.add(
          DashboardDue(group: g, daysLeft: days, pace: signals[g.key]?.pace),
        );
      }
      final retakes = [
        for (final t in g.tasks)
          if (t.status == TaskStatus.retake) t.unitKey,
      ];
      if (retakes.isNotEmpty) {
        retakeCards.add(g.key);
        retakeUnits.addAll(retakes);
      }
    }
    dueSoon.sort((a, b) {
      final d = a.daysLeft.compareTo(b.daysLeft);
      return d != 0 ? d : b.remaining.compareTo(a.remaining);
    });

    final events = [
      ...this.events(from: day, to: plus(2)).values.expand((e) => e),
      ...cardEvents(from: day, to: plus(2)).values.expand((e) => e),
    ]..sort(_byWhen);

    // One read of the statistics facts for the three ranges.
    final facts = statsFacts(null, null);
    final weekFrom = plus(-((day.weekday - settings.weekStart) % 7));
    DateTime weekPlus(int days) =>
        DateTime(weekFrom.year, weekFrom.month, weekFrom.day + days);
    StatsSlice range(DateTime from, DateTime to) =>
        statsOf(facts, from, to, StatsBucket.week, filtered: false).total;

    return Dashboard(
      day: day,
      today: today,
      todayPlan: _todayPlan(groups, now),
      todayStats: range(day, plus(1)),
      running: runningTimer(),
      timerTarget: timerTarget(),
      dueSoon: dueSoon.take(dueLimit).toList(),
      events: events,
      holidays: holidays(from: day, to: plus(2)),
      retakeCuts: retakeUnits.length,
      retakeCards: retakeCards,
      // The groups hold the same rows as [taskRows]: no second read.
      waiting: TaskReads.holdingOf(groups.expand((g) => g.tasks)).waiting,
      thisWeek: range(weekFrom, weekPlus(7)),
      lastWeek: range(weekPlus(-7), weekFrom),
      weekFrom: weekFrom,
    );
  }

  /// The cards planned for today ([Dashboard.todayPlan]).
  List<DashboardPlan> _todayPlan(List<PartGroup> groups, DateTime now) {
    final dayStart = settings.dayStartMinutes;
    final rest = settings.restWeekdays;
    final off = daysOff();
    final holiday = restHoliday();
    DateTime dateOf(DateTime t) {
      final d = dayRange(t, dayStart).start;
      return DateTime(d.year, d.month, d.day);
    }

    int workDays(DateTime from, DateTime to) => workDaysBetween(
      from,
      to,
      restWeekdays: rest,
      daysOff: off,
      isHoliday: holiday,
    );

    final today = dateOf(now);
    final out = <DashboardPlan>[];
    for (final g in groups) {
      if (!g.status.isOpen) continue;
      final span = g.planSpans
          .where(
            (s) =>
                !today.isBefore(dateOf(s.start)) &&
                !today.isAfter(dateOf(s.end)),
          )
          .firstOrNull;
      if (span == null) continue;
      final pace = paceFor(
        g,
        now,
        dayStartMinutes: dayStart,
        restWeekdays: rest,
        daysOff: off,
        isHoliday: holiday,
      )!;
      out.add(
        DashboardPlan(
          group: g,
          span: span,
          pace: pace,
          spanDay: workDays(dateOf(span.start), today),
          spanDays: workDays(dateOf(span.start), dateOf(span.end)),
        ),
      );
    }
    out.sort((a, b) {
      final c = a.spanEnd.compareTo(b.spanEnd);
      return c != 0 ? c : a.group.key.compareTo(b.group.key);
    });
    return out;
  }

  /// Events by day, all-day first, then time, then id — as [events] lists.
  static int _byWhen(EventRow a, EventRow b) {
    final d = a.date.compareTo(b.date);
    if (d != 0) return d;
    final ta = a.timeMinutes ?? -1;
    final tb = b.timeMinutes ?? -1;
    return ta != tb ? ta.compareTo(tb) : a.id.compareTo(b.id);
  }
}
