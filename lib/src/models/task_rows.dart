/// One row per task, rolled up into the cards the views show. Pure Dart —
/// filled by the services layer.
library;

import 'card_key.dart';
import 'catalogue.dart';
import 'cut_numbers.dart';

/// One live task with everything the views show about it.
/// One span of the user's work plan (유저 2026-11-29: a card has several):
/// its own bar on the work tab. [end] is an instant like a deadline (the
/// end of its last day); [lane] is its pinned line, null when placed
/// automatically.
class PlanSpan {
  const PlanSpan({
    required this.id,
    required this.start,
    required this.end,
    this.lane,
  });

  final int id;
  final DateTime start;
  final DateTime end;
  final int? lane;

  /// The key of its bar on the work tab ([Span.key]).
  String get key => 'span:$id';

  @override
  bool operator ==(Object other) =>
      other is PlanSpan &&
      other.id == id &&
      other.start == start &&
      other.end == end &&
      other.lane == lane;

  @override
  int get hashCode => Object.hash(id, start, end, lane);
}

/// Whether [a] and [b] hold equal elements in the same order.
bool sameList<T>(List<T> a, List<T> b, [bool Function(T, T)? same]) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!(same == null ? a[i] == b[i] : same(a[i], b[i]))) return false;
  }
  return true;
}

class TaskRow {
  const TaskRow({
    required this.id,
    required this.status,
    required this.take,
    required this.workId,
    required this.workTitle,
    this.clientName,
    this.workColor,
    this.clientColor,
    required this.episodeId,
    required this.episodeNumber,
    required this.stageId,
    required this.stageName,
    this.stagePosition = 0,
    this.cutId,
    this.cutNumber,
    this.lengthMs,
    this.itemId,
    this.itemLabel,
    this.scene,
    this.note,
    this.partId,
    this.partLabel,
    this.plannedCutCount,
    this.receivedAt,
    this.ownDueAt,
    this.partDueAt,
    this.ownPlanStartAt,
    this.ownPlanEndAt,
    this.partPlanStartAt,
    this.partPlanEndAt,
    this.ownPlans = const [],
    this.cardPlans = const [],
    this.ownKickoffAt,
    this.partKickoffAt,
    this.sharedHeadCutId,
    this.sharedLabel,
    this.worked = Duration.zero,
    this.ownDueRevisions = 0,
    this.partDueRevisions = 0,
    this.ownFirstDueAt,
    this.partFirstDueAt,
    this.ownWaitState,
    this.ownWaitReason,
    this.ownWaitUntil,
    this.partWaiting = false,
    this.partWaitReason,
    this.partWaitUntil,
    this.handedOffAt,
    this.handedOffNote,
    this.archived = false,
    this.handedIn = const {},
  });

  /// When each take was handed in, take → time (1 the first hand-in, what
  /// statistics count; 2 for T2, …); takes not handed in are missing.
  final Map<int, DateTime> handedIn;

  /// Put away (보관) — only in lists asked with `includeArchived`.
  final bool archived;

  /// Handed off to someone else (빠짐) — only in lists asked with
  /// `includeHandedOff`.
  final DateTime? handedOffAt;
  final String? handedOffNote;

  bool get handedOff => handedOffAt != null;

  final int id;
  final TaskStatus status;

  /// 1 for the first take, 2 for T2, …
  final int take;
  final int workId;
  final String workTitle;

  /// The work's client, if it has one, and the colour picked for it.
  final String? clientName;

  /// The work's own colour (유저 2026-11-30), null when none is set.
  final int? workColor;
  final int? clientColor;
  final int episodeId;
  final String episodeNumber;
  final int stageId;
  final String stageName;

  /// The stage's place in its work's stage list (sort stages by this, not
  /// by id: ids follow when a stage was added, not where it stands).
  final int stagePosition;
  final int? cutId;
  final String? cutNumber;
  final int? lengthMs;

  /// The task's memo, if any.
  final String? note;

  /// The cut's scene (stored value), null without scenes; [cutNumber]
  /// already reads with it (`S1 C001`).
  final String? scene;

  /// The item (콘티 · a character — work not per cut, 유저 2026-11-29)
  /// this task is the work of, instead of a cut.
  final int? itemId;
  final String? itemLabel;
  final int? partId;
  final String? partLabel;
  final int? plannedCutCount;
  final DateTime? receivedAt;

  /// The task's own deadline, if it set one.
  final DateTime? ownDueAt;

  /// The part's deadline for this stage, if any.
  final DateTime? partDueAt;

  /// The user's own plan for this cut, if set (overrides the part's).
  final DateTime? ownPlanStartAt;
  final DateTime? ownPlanEndAt;

  /// The user's plan for the part × stage, if any.
  final DateTime? partPlanStartAt;
  final DateTime? partPlanEndAt;

  /// The plan's spans: this task's own (a cut's own
  /// inside its card), and its card's. The four dates above are their
  /// first start and last end.
  final List<PlanSpan> ownPlans;
  final List<PlanSpan> cardPlans;

  /// When production work began for this cut, if set (overrides the
  /// part's), and for the part × stage.
  final DateTime? ownKickoffAt;
  final DateTime? partKickoffAt;

  /// For a cut in a shared (겸용) group: the group's first cut, and the
  /// group's label (`C012-014`). Each cut keeps its own length and pay.
  final int? sharedHeadCutId;
  final String? sharedLabel;

  /// The production kickoff: the cut's own, else the part's.
  DateTime? get kickoffAt => ownKickoffAt ?? partKickoffAt;

  /// True when [kickoffAt] is the part's (the task set none).
  bool get kickoffFromPart => ownKickoffAt == null && partKickoffAt != null;

  /// Timer time recorded on this task.
  final Duration worked;

  /// The deadline that applies: the task's own, else its part's.
  DateTime? get dueAt => ownDueAt ?? partDueAt;

  /// How many revisions the task's own deadline and its part's have
  /// (1st, 2nd … — see [CatalogueStore.extendDue]).
  final int ownDueRevisions;
  final int partDueRevisions;

  /// Revision 1 of each.
  final DateTime? ownFirstDueAt;
  final DateTime? partFirstDueAt;

  /// Which revision [dueAt] is: a cut's own deadline continues its part's
  /// (part 1st → the cut's own = 2nd), 0 with no deadline.
  int get dueRevision => dueAt == null
      ? 0
      : ownDueAt != null
      ? ownDueRevisions + (partId != null ? partDueRevisions : 0)
      : partDueRevisions;

  /// The first deadline ever given: the part's revision 1, else the task's.
  DateTime? get firstDueAt => partFirstDueAt ?? ownFirstDueAt ?? dueAt;

  /// Times the deadline was extended (revisions after the first).
  int get dueExtensions => dueRevision > 1 ? dueRevision - 1 : 0;

  /// The task's own waiting override: 1 waiting, 0 not, null = follow the
  /// part × stage.
  final int? ownWaitState;
  final String? ownWaitReason;
  final DateTime? ownWaitUntil;

  /// The part × stage is on hold.
  final bool partWaiting;
  final String? partWaitReason;
  final DateTime? partWaitUntil;

  /// On hold (대기): not yet workable — not counted as in hand, still
  /// counted in the daily pace (the deadline does not move).
  bool get waiting => ownWaitState == null ? partWaiting : ownWaitState == 1;

  /// True when [waiting] comes from the part × stage.
  bool get waitingFromPart => ownWaitState == null && partWaiting;

  /// Why, and until when it is expected (both optional).
  String? get waitReason =>
      ownWaitState == null ? partWaitReason : ownWaitReason;
  DateTime? get waitUntil =>
      ownWaitState == null ? partWaitUntil : ownWaitUntil;

  /// In the user's hands: open and not waiting.
  bool get inHand => status.isOpen && !waiting;

  /// True when [dueAt] is the part's deadline (the task set none).
  bool get dueFromPart => ownDueAt == null && partDueAt != null;

  /// When the user plans to start: the cut's own, else the part's.
  DateTime? get planStartAt => ownPlanStartAt ?? partPlanStartAt;

  /// When the user plans to finish: the cut's own, else the part's.
  DateTime? get planEndAt => ownPlanEndAt ?? partPlanEndAt;

  /// True when a cut in a part carries its own plan (either end).
  bool get planOverridden =>
      partId != null && (ownPlanStartAt != null || ownPlanEndAt != null);

  /// Days between planned finish and deadline; negative = planned late.
  int? get slackDays => _slack(planEndAt, dueAt);

  /// True when a cut in a part carries its own deadline.
  bool get dueOverridden => partId != null && ownDueAt != null;

  /// Every field equal (a test holds the list to the fields): the row
  /// shows the same in every view.
  bool sameAs(TaskRow o) =>
      identical(this, o) ||
      archived == o.archived &&
          handedIn.length == o.handedIn.length &&
          handedIn.entries.every((e) => o.handedIn[e.key] == e.value) &&
          handedOffAt == o.handedOffAt &&
          handedOffNote == o.handedOffNote &&
          id == o.id &&
          status == o.status &&
          take == o.take &&
          workId == o.workId &&
          workTitle == o.workTitle &&
          clientName == o.clientName &&
          workColor == o.workColor &&
          clientColor == o.clientColor &&
          episodeId == o.episodeId &&
          episodeNumber == o.episodeNumber &&
          stageId == o.stageId &&
          stageName == o.stageName &&
          stagePosition == o.stagePosition &&
          cutId == o.cutId &&
          cutNumber == o.cutNumber &&
          lengthMs == o.lengthMs &&
          note == o.note &&
          scene == o.scene &&
          itemId == o.itemId &&
          itemLabel == o.itemLabel &&
          partId == o.partId &&
          partLabel == o.partLabel &&
          plannedCutCount == o.plannedCutCount &&
          receivedAt == o.receivedAt &&
          ownDueAt == o.ownDueAt &&
          partDueAt == o.partDueAt &&
          ownPlanStartAt == o.ownPlanStartAt &&
          ownPlanEndAt == o.ownPlanEndAt &&
          partPlanStartAt == o.partPlanStartAt &&
          partPlanEndAt == o.partPlanEndAt &&
          ownKickoffAt == o.ownKickoffAt &&
          partKickoffAt == o.partKickoffAt &&
          sharedHeadCutId == o.sharedHeadCutId &&
          sharedLabel == o.sharedLabel &&
          worked == o.worked &&
          ownDueRevisions == o.ownDueRevisions &&
          partDueRevisions == o.partDueRevisions &&
          ownFirstDueAt == o.ownFirstDueAt &&
          partFirstDueAt == o.partFirstDueAt &&
          ownWaitState == o.ownWaitState &&
          ownWaitReason == o.ownWaitReason &&
          ownWaitUntil == o.ownWaitUntil &&
          partWaiting == o.partWaiting &&
          partWaitReason == o.partWaitReason &&
          partWaitUntil == o.partWaitUntil &&
          sameList(ownPlans, o.ownPlans) &&
          sameList(cardPlans, o.cardPlans);

  /// The cut number, or the item's label.
  String get unitLabel => cutNumber ?? itemLabel ?? '';

  bool get isOpen => status.isOpen;

  /// What counts as one cut in progress, pace and statistics (유저
  /// 2026-11-28): a shared (겸용) group's tasks of one stage are one; any
  /// other task is one by itself. Pay stays per task. The SQL counts use
  /// the same key (`unitKeySql`).
  String get unitKey =>
      sharedHeadCutId == null ? 't$id' : 'h$stageId:$sharedHeadCutId';

  /// The rows that make one schedule unit share this key: a part × stage;
  /// the "no part" cuts of an episode × stage; or the items of an episode
  /// × stage.
  String get groupKey => cardKey(
    stageId: stageId,
    partId: partId,
    episodeId: episodeId,
    items: itemId != null,
  );
}

extension TaskStatusRules on TaskStatus {
  /// Still in the user's hands, with work to do: everything before the
  /// submission (the 「보유」 cuts, what the daily pace counts).
  /// 2026-11-28 유저: 완료와 제출 합침 — "open" and "needs work" are one.
  bool get isOpen => this != TaskStatus.submitted;

  /// Handed to production: submitted.
  bool get isHanded => this == TaskStatus.submitted;

  /// Sort order when urgency matters: retake first, submitted last.
  int get urgency => switch (this) {
    TaskStatus.retake => 0,
    TaskStatus.inProgress => 1,
    TaskStatus.received => 2,
    TaskStatus.submitted => 3,
  };
}

/// The status of a group from its tasks' statuses: all submitted →
/// submitted; any retake → retake; all received → received; otherwise
/// in progress.
TaskStatus deriveStatus(Map<TaskStatus, int> counts) {
  final total = counts.values.fold(0, (a, b) => a + b);
  int n(TaskStatus s) => counts[s] ?? 0;
  if (total == 0 || n(TaskStatus.received) == total) {
    return TaskStatus.received;
  }
  if (n(TaskStatus.submitted) == total) return TaskStatus.submitted;
  if (n(TaskStatus.retake) > 0) return TaskStatus.retake;
  return TaskStatus.inProgress;
}

/// What kind of schedule unit a [PartGroup] is.
enum GroupKind {
  /// A part × stage.
  part,

  /// An episode's cuts outside any part, for one stage.
  noPart,

  /// The items of an episode × stage (콘티 · characters — 유저 2026-11-29).
  items,
}

/// Where a deadline lives: a part × stage, or one task's own (a cut's
/// override, an item's).
class DueTarget {
  const DueTarget.part(int this.partId, int this.stageId) : taskId = null;
  const DueTarget.task(int this.taskId) : partId = null, stageId = null;

  final int? partId;
  final int? stageId;
  final int? taskId;

  @override
  bool operator ==(Object other) =>
      other is DueTarget &&
      other.partId == partId &&
      other.stageId == stageId &&
      other.taskId == taskId;

  @override
  int get hashCode => Object.hash(partId, stageId, taskId);
}

/// How many cuts [rows] make, a shared group counting once
/// ([TaskRow.unitKey]).
int unitCount(Iterable<TaskRow> rows) =>
    {for (final t in rows) t.unitKey}.length;

/// One revision of a deadline: 1 = the first, 2 = after one extension …
typedef DueRevision = ({int revision, DateTime dueAt, DateTime createdAt});

/// The name the views use for a schedule unit.
typedef PartStageRow = PartGroup;

/// A schedule unit: a part × stage with its cut tasks, the part-less cuts
/// of an episode × stage, or the items of an episode × stage.
class PartGroup {
  PartGroup(this.tasks) : assert(tasks.isNotEmpty);

  /// The group's tasks, in cut order.
  final List<TaskRow> tasks;

  TaskRow get _first => tasks.first;
  String get key => _first.groupKey;

  /// The same tasks, each [TaskRow.sameAs]: the card shows the same.
  bool sameAs(PartGroup o) =>
      identical(this, o) || sameList(tasks, o.tasks, (a, b) => a.sameAs(b));

  /// Every task of the unit is put away (보관).
  bool get archived => tasks.every((t) => t.archived);

  GroupKind get kind => _first.itemId != null
      ? GroupKind.items
      : _first.partId == null
      ? GroupKind.noPart
      : GroupKind.part;
  int get workId => _first.workId;
  int get episodeId => _first.episodeId;
  String get workTitle => _first.workTitle;
  String get episodeNumber => _first.episodeNumber;
  int get stageId => _first.stageId;
  String get stageName => _first.stageName;
  int get stagePosition => _first.stagePosition;
  String? get clientName => _first.clientName;
  int? get workColor => _first.workColor;
  int? get clientColor => _first.clientColor;
  int? get partId => _first.partId;
  int? get plannedCutCount => _first.plannedCutCount;

  /// The part's label; null for [GroupKind.noPart] (the views say
  /// "no part") and for [GroupKind.items].
  String? get partLabel => _first.partLabel;

  /// Cuts in the unit, a shared group counting once ([unitCount]) — as
  /// do [counts], [handed], [toSubmit], [inHand] and [waiting]. [pay]
  /// stays per cut.
  int get total => unitCount(tasks);

  Map<TaskStatus, int> get counts {
    final keys = <TaskStatus, Set<String>>{};
    for (final t in tasks) {
      (keys[t.status] ??= {}).add(t.unitKey);
    }
    return {for (final e in keys.entries) e.key: e.value.length};
  }

  /// Cuts submitted — the 3 in "3/6".
  int get handed => unitCount(tasks.where((t) => t.status.isHanded));

  /// Cuts not handed in yet — the count at the right
  /// end of a timeline row.
  int get toSubmit => unitCount(tasks.where((t) => t.status.isOpen));

  /// Open cuts in hand (not waiting) — the 「보유」 count.
  int get inHand => unitCount(tasks.where((t) => t.inHand));

  /// Open cuts on hold.
  int get waiting =>
      unitCount(tasks.where((t) => t.status.isOpen && t.waiting));

  /// The part × stage itself is on hold (cuts may override).
  bool get partWaiting => _first.partWaiting;
  String? get partWaitReason => _first.partWaitReason;
  DateTime? get partWaitUntil => _first.partWaitUntil;

  /// Which revision the group's deadline is (1st, 2nd …), 0 with none.
  int get dueRevision => switch (kind) {
    GroupKind.part => _first.partDueAt == null ? 0 : _first.partDueRevisions,
    GroupKind.noPart || GroupKind.items => tasks.fold(
      0,
      (m, t) => t.dueRevision > m ? t.dueRevision : m,
    ),
  };

  /// The group's first deadline (revision 1).
  DateTime? get firstDueAt => switch (kind) {
    GroupKind.part => _first.partFirstDueAt ?? _first.partDueAt,
    GroupKind.noPart ||
    GroupKind.items => _earliest(tasks.map((t) => t.firstDueAt)),
  };

  TaskStatus get status => deriveStatus(counts);

  /// Work in hand: some task still to hand in, neither handed off (빠짐)
  /// nor put away (보관). Only these hold a place on the work chart's
  /// lanes; the rest show there, when the shared filter asks, in the
  /// room left over ([layoutLanes]'s trailing bars).
  bool get live =>
      tasks.any((t) => t.status.isOpen && !t.handedOff && !t.archived);

  /// Not on the work chart yet, and to be put there: work in the user's
  /// hands ([live], some of it not on hold) with no plan of its own. The
  /// strip under the work chart lists exactly these (유저 2026-12-24:
  /// only what the user planned is a bar) — never a card that has one.
  bool get unplanned => live && inHand > 0 && planSpans.isEmpty;

  /// Nothing left to hand in, and some of it handed in by the user (the
  /// rest handed off, 빠짐). Drawn as strong as work in hand, with the
  /// done mark on it (유저 2026-12-25: no fading of what is done).
  bool get done =>
      tasks.any((t) => t.status.isHanded) &&
      tasks.every((t) => t.status.isHanded || t.handedOff);

  /// Drawn faded wherever it shows — the list's line, the schedule
  /// chart's and the work chart's bars (one rule for all of them): not
  /// [done], and either not [live] (handed off or put away) or waiting
  /// with nothing in hand.
  bool get faded => !done && (!live || (waiting > 0 && inHand == 0));

  /// The part's deadline for the stage; for part-less cuts and items, the
  /// earliest of their deadlines.
  DateTime? get dueAt => switch (kind) {
    GroupKind.part => _first.partDueAt,
    GroupKind.noPart || GroupKind.items => _earliest(tasks.map((t) => t.dueAt)),
  };

  /// The production kickoff: the part's; for part-less cuts and items, the
  /// earliest.
  DateTime? get kickoffAt => switch (kind) {
    GroupKind.part => _first.partKickoffAt,
    GroupKind.noPart ||
    GroupKind.items => _earliest(tasks.map((t) => t.kickoffAt)),
  };

  /// The item labels in order ("A파트 콘티, B파트 콘티"): what an items card
  /// holds.
  List<String> get itemLabels => [
    for (final t in tasks)
      if (t.itemLabel != null) t.itemLabel!,
  ];

  /// The cut numbers as ranges ("C100~C103, C105"): the label of a
  /// part-less unit.
  String get cutsLabel => formatCutNumbers([
    for (final t in tasks)
      if (t.cutNumber != null) t.cutNumber!,
  ]);

  /// The card's plan spans (유저 2026-11-29: several), each a bar on the
  /// work tab: the part × stage's, or the episode × stage's (part-less
  /// cuts, items).
  List<PlanSpan> get planSpans => _first.cardPlans;

  DateTime? get planStartAt => switch (kind) {
    GroupKind.part => _first.partPlanStartAt,
    GroupKind.noPart ||
    GroupKind.items => _earliest(tasks.map((t) => t.planStartAt)),
  };

  /// The user's planned finish: the part's; for part-less cuts and items,
  /// the latest.
  DateTime? get planEndAt => switch (kind) {
    GroupKind.part => _first.partPlanEndAt,
    GroupKind.noPart ||
    GroupKind.items => _latest(tasks.map((t) => t.planEndAt)),
  };

  /// Days of margin between the planned finish and the deadline;
  /// negative = the plan runs past the deadline. Null if either is unset.
  int? get slackDays => _slack(planEndAt, dueAt);

  /// When the earliest task arrived.
  DateTime? get startAt => _earliest(tasks.map((t) => t.receivedAt));

  Duration get worked => tasks.fold(Duration.zero, (a, t) => a + t.worked);
}

int? _slack(DateTime? planEnd, DateTime? due) =>
    planEnd == null || due == null ? null : daysBetween(planEnd, due);

DateTime? _latest(Iterable<DateTime?> times) {
  DateTime? l;
  for (final t in times) {
    if (t != null && (l == null || t.isAfter(l))) l = t;
  }
  return l;
}

DateTime? _earliest(Iterable<DateTime?> times) {
  DateTime? e;
  for (final t in times) {
    if (t != null && (e == null || t.isBefore(e))) e = t;
  }
  return e;
}

/// The soonest deadline first, no deadline last.
int byDue(PartGroup a, PartGroup b) {
  final da = a.dueAt;
  final db = b.dueAt;
  if (da == null || db == null) {
    return da == db ? 0 : (da == null ? 1 : -1);
  }
  return da.compareTo(db);
}

/// Rolls [rows] (already in display order) into groups and sorts them:
/// groups in [manualOrder] (group key → position) first, in that order;
/// the rest by deadline, no deadline last; ties keep display order.
List<PartGroup> groupRows(
  Iterable<TaskRow> rows, {
  Map<String, int> manualOrder = const {},
}) {
  final byKey = <String, List<TaskRow>>{};
  for (final r in rows) {
    (byKey[r.groupKey] ??= []).add(r);
  }
  final groups = [for (final list in byKey.values) PartGroup(list)];
  final order = {for (var i = 0; i < groups.length; i++) groups[i]: i};
  groups.sort((a, b) {
    final ma = manualOrder[a.key];
    final mb = manualOrder[b.key];
    if (ma != null || mb != null) {
      if (ma == null) return 1;
      if (mb == null) return -1;
      if (ma != mb) return ma.compareTo(mb);
    }
    final c = byDue(a, b);
    return c != 0 ? c : order[a]!.compareTo(order[b]!);
  });
  return groups;
}

/// [tasks] as the cuts show: a shared (겸용) group of one stage is one
/// ([TaskRow.unitKey]), in the order first seen.
List<List<TaskRow>> cutUnits(Iterable<TaskRow> tasks) {
  final by = <String, List<TaskRow>>{};
  for (final t in tasks) {
    (by[t.unitKey] ??= []).add(t);
  }
  return by.values.toList();
}
