import 'holidays.dart';
import 'lanes.dart';
import 'progress.dart';
import 'stats.dart';
import 'work_interval.dart';

/// What the schedule tabs show, read in one go (유저 2026-11-30: lighter
/// — the cards, their signals and the calendar's lanes each read every
/// task; here they share one read).
class ScheduleBoard {
  const ScheduleBoard({
    required this.groups,
    required this.signals,
    required this.layout,
    required this.unplaced,
    required this.paces,
  });

  /// The cards (`CatalogueStore.partGroups` with the same flags).
  final List<PartGroup> groups;

  /// Each card's signals, by key (`CatalogueStore.signals`).
  final Map<String, GroupSignals> signals;

  /// The calendar's lanes over the open cards
  /// (`CatalogueStore.calendarLayout`), and the cards it could not place.
  final LaneLayout layout;
  final List<String> unplaced;

  /// `CatalogueStore.stagePaces`.
  final List<StagePace> paces;

  /// This board with what [previous] already held given back as
  /// [previous]'s own objects (유저 2026-11-30: after a write only the
  /// changed cards are new): each card and each card's signals that show
  /// the same ([PartGroup.sameAs], [GroupSignals.sameAs]), and the lanes
  /// when no bar moved ([LaneLayout.sameAs]). A view then skips whatever
  /// is `identical` to what it drew.
  ScheduleBoard reusing(ScheduleBoard previous) {
    final cards = {for (final g in previous.groups) g.key: g};
    return ScheduleBoard(
      groups: [
        for (final g in groups)
          switch (cards[g.key]) {
            final old? when old.sameAs(g) => old,
            _ => g,
          },
      ],
      signals: {
        for (final MapEntry(:key, :value) in signals.entries)
          key: switch (previous.signals[key]) {
            final old? when old.sameAs(value) => old,
            _ => value,
          },
      },
      layout: previous.layout.sameAs(layout) ? previous.layout : layout,
      unplaced: unplaced,
      paces: paces,
    );
  }
}

/// One card due soon on the dashboard: its production deadline within the
/// window (or past), what is left and what today asks.
class DashboardDue {
  const DashboardDue({
    required this.group,
    required this.daysLeft,
    required this.pace,
  });

  final PartGroup group;

  /// Days to the production deadline (0 = today, negative = late).
  final int daysLeft;

  /// The card's pace ([paceFor], the pace-end setting) — the same value
  /// as the list card's "cuts a day".
  final Pace? pace;

  /// Cuts not yet worked through (received, in progress, retake).
  int get remaining =>
      pace?.remaining ?? unitCount(group.tasks.where((t) => t.status.isOpen));

  /// What today asks of this card ([Pace.today]).
  double get perDay => pace?.today ?? 0;

  /// Past the deadline, or cuts left with no working day.
  bool get late => daysLeft < 0 || (pace?.behind ?? false);
}

/// One card planned for today (유저 2026-11-29): today falls in [span],
/// one of its plan's spans.
class DashboardPlan {
  const DashboardPlan({
    required this.group,
    required this.span,
    required this.pace,
    required this.spanDay,
    required this.spanDays,
  });

  final PartGroup group;

  /// The span today is in.
  final PlanSpan span;

  /// The plan pace ([paceFor] with the plan's spans): cuts left over the
  /// working days left in all of them.
  final Pace pace;

  /// Today is working day [spanDay] of the span's [spanDays] (both count
  /// days off out; [spanDay] is 0 on a day off before its first).
  final int spanDay;
  final int spanDays;

  /// What today asks of this card by the plan ([Pace.today]).
  double get today => pace.today;

  /// Cuts not yet worked through.
  int get remaining => pace.remaining;

  /// When this span ends.
  DateTime get spanEnd => span.end;
}

/// The dashboard tab (유저 2026-11-28), read in one go: today, cards due
/// soon, today's and tomorrow's schedule, what needs attention, and this
/// week against the last. Every figure comes from the same reads as the
/// today list ([TodayView]), the signals ([GroupSignals]) and the
/// statistics ([StatsSlice]).
class Dashboard {
  const Dashboard({
    required this.day,
    required this.today,
    required this.todayStats,
    required this.running,
    required this.timerTarget,
    required this.dueSoon,
    required this.events,
    required this.holidays,
    required this.retakeCuts,
    required this.retakeCards,
    required this.waiting,
    required this.thisWeek,
    required this.lastWeek,
    required this.weekFrom,
    this.todayPlan = const [],
  });

  /// The work day the dashboard is for (local date; the day start
  /// setting decides when it turns).
  final DateTime day;

  // ---- today ----

  /// The today list: [TodayView.cutsToday] is the cuts every open card
  /// asks of today, summed; [TodayView.late] the late count.
  final TodayView today;

  /// Today as a statistics range: [StatsSlice.handed] the cuts handed in
  /// (submitted) today, [StatsSlice.worked] the timer time.
  final StatsSlice todayStats;

  /// The running timer stretch, if any, and the timer's target task.
  final WorkInterval? running;
  final int? timerTarget;

  int get cutsHandedToday => todayStats.handed;
  Duration get workedToday => todayStats.worked;

  /// Cards whose work plan has today in one of its spans (유저 2026-11-29),
  /// the span ending soonest first — apart from [today], which goes by
  /// the production schedule.
  final List<DashboardPlan> todayPlan;

  // ---- due soon ----

  /// Open cards whose production deadline is within the window or past,
  /// soonest (most late) first.
  final List<DashboardDue> dueSoon;

  // ---- today and tomorrow ----

  /// Events of today and tomorrow — on a card, on an episode, on nothing
  /// (dubbing, meetings, days off) — by day, all-day first, then time.
  final List<EventRow> events;

  /// Public holidays today and tomorrow (the holiday country setting).
  final List<Holiday> holidays;

  // ---- attention ----

  /// Late open cards and cuts ([TodayView.late]).
  int get late => today.late;

  /// Cuts in retake (a shared group once), and the cards holding them.
  final int retakeCuts;
  final List<String> retakeCards;

  /// Open cuts on hold (the store's `holding().waiting`).
  final int waiting;

  // ---- this week ----

  /// This week so far and the whole week before, as statistics ranges
  /// (the week start setting): [StatsSlice.handed], [StatsSlice.worked],
  /// [StatsSlice.earned] per currency.
  final StatsSlice thisWeek;
  final StatsSlice lastWeek;

  /// The first day of this week (local date).
  final DateTime weekFrom;
}
