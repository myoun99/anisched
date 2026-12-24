/// What the dates and the pace say of a card — its deadline and plan
/// signals — and the "today" list made of them. Pure Dart.
library;

import 'catalogue.dart';
import 'pace.dart';
import 'task_rows.dart';

/// The deadline signal: only the production deadline counts here — never
/// the user's plan or pace. D-n and days late always come from `dueAt`.
sealed class DueSignal {
  const DueSignal();
}

/// Every cut is submitted — out of the user's hands.
final class DueSubmitted extends DueSignal {
  const DueSubmitted();
}

/// No deadline set.
final class DueNone extends DueSignal {
  const DueNone();
}

/// Past the deadline by [days] (≥ 1).
final class DueLate extends DueSignal {
  const DueLate(this.days);

  final int days;
}

/// [days] left to the deadline (0 = due today).
final class DueDaysLeft extends DueSignal {
  const DueDaysLeft(this.days);

  final int days;
}

/// The deadline signal for [group] as of [now].
DueSignal dueSignal(
  PartGroup group, {
  required DateTime now,
  int dayStartMinutes = 0,
}) {
  if (group.status == TaskStatus.submitted) return const DueSubmitted();
  final due = group.dueAt;
  if (due == null) return const DueNone();
  final days = dueInDays(due, now, dayStartMinutes);
  return days < 0 ? DueLate(-days) : DueDaysLeft(days);
}

/// The plan signal: how the user's own plan and pace look. Separate from
/// [DueSignal] by design.
sealed class PlanSignal {
  const PlanSignal();
}

/// Nothing to flag (or the unit is out of the user's hands).
final class PlanNone extends PlanSignal {
  const PlanNone();
}

/// The planned finish is after the deadline.
final class PlanOver extends PlanSignal {
  const PlanOver();
}

/// The planned start has come, but nothing has been started.
final class PlanLateStart extends PlanSignal {
  const PlanLateStart();
}

/// The needed pace is above 1.5 × the recent average (or no working day
/// is left).
final class PlanHard extends PlanSignal {
  const PlanHard();
}

/// The needed pace is above the recent average.
final class PlanTight extends PlanSignal {
  const PlanTight();
}

/// The planned start is later than today.
final class PlanNotStarted extends PlanSignal {
  const PlanNotStarted(this.startAt);

  final DateTime startAt;
}

/// The plan signal for [group] as of [now]. [pace] is the group's needed
/// pace ([paceFor]); [recentPerDay] is the recent average for its stage.
/// Priority: over > late start > hard > tight > not started.
PlanSignal planSignal(
  PartGroup group, {
  required DateTime now,
  int dayStartMinutes = 0,
  Pace? pace,
  double? recentPerDay,
}) {
  final status = group.status;
  if (!status.isOpen) return const PlanNone();
  final slack = group.slackDays;
  if (slack != null && slack < 0) return const PlanOver();
  final start = group.planStartAt;
  final toStart = start == null ? null : dueInDays(start, now, dayStartMinutes);
  if (toStart != null && toStart <= 0 && status == TaskStatus.received) {
    return const PlanLateStart();
  }
  if (pace != null) {
    switch (paceLevel(pace, recentPerDay)) {
      case PaceLevel.over:
        return const PlanHard();
      case PaceLevel.tight:
        return const PlanTight();
      case PaceLevel.ok:
      case PaceLevel.unknown:
        break;
    }
  }
  if (start != null && toStart != null && toStart > 0) {
    return PlanNotStarted(start);
  }
  return const PlanNone();
}

/// Both signals and the needed pace for one group, as the views show them.
class GroupSignals {
  const GroupSignals({required this.due, required this.plan, this.pace});

  final DueSignal due;
  final PlanSignal plan;
  final Pace? pace;

  /// The same signals and pace.
  bool sameAs(GroupSignals o) =>
      identical(this, o) ||
      _sameDue(due, o.due) &&
          _samePlan(plan, o.plan) &&
          _samePace(pace, o.pace);

  static bool _sameDue(DueSignal a, DueSignal b) => switch ((a, b)) {
    (DueLate(days: final x), DueLate(days: final y)) => x == y,
    (DueDaysLeft(days: final x), DueDaysLeft(days: final y)) => x == y,
    _ => a.runtimeType == b.runtimeType,
  };

  static bool _samePlan(PlanSignal a, PlanSignal b) => switch ((a, b)) {
    (PlanNotStarted(startAt: final x), PlanNotStarted(startAt: final y)) =>
      x == y,
    _ => a.runtimeType == b.runtimeType,
  };

  static bool _samePace(Pace? a, Pace? b) => a == null || b == null
      ? a == b
      : a.remaining == b.remaining &&
            a.workDays == b.workDays &&
            a.startsLater == b.startsLater &&
            a.end == b.end &&
            a.restToday == b.restToday &&
            a.outsidePlan == b.outsidePlan;
}

/// One entry of the "today" list.
class TodayEntry {
  const TodayEntry({
    required this.group,
    required this.dueInDays,
    required this.pace,
    required this.beforePlan,
    required this.planStarted,
    this.due = const DueNone(),
    this.plan = const PlanNone(),
  });

  final PartGroup group;

  /// Deadline signal ([dueSignal]).
  final DueSignal due;

  /// Plan signal ([planSignal]) against the stage's recent average.
  final PlanSignal plan;

  /// Days left to the deadline; negative = late; null = no deadline.
  final int? dueInDays;

  /// Cuts per day needed, or null without an end date.
  final Pace? pace;

  /// The planned start is after today: show dimmed ("starts 12/7").
  final bool beforePlan;

  /// The planned start has come (even if the planned end has passed).
  final bool planStarted;
}

/// The "today" view: its entries, the late count and today's cut total.
class TodayView {
  const TodayView({
    required this.entries,
    required this.late,
    required this.cutsToday,
  });

  static const empty = TodayView(entries: [], late: 0, cutsToday: 0);

  final List<TodayEntry> entries;

  /// Late open groups plus late open cuts with their own deadline.
  final int late;

  /// What every open group asks of today, summed.
  final double cutsToday;
}
