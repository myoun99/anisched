/// Read models for the views: one row per task, rolled up into part × stage
/// groups. Pure Dart — filled by the services layer.
library;

import 'catalogue.dart';
import 'cut_numbers.dart';

/// One cut of an episode, as the registration grid shows it. A cut in a
/// shared (겸용) group carries the group's first cut and label; an
/// archived cut (a missing number taken out) is [archived].
/// A client (회사) as the pickers and settings show it. [color] is an ARGB
/// value the user picked (유저 2026-11-28); null shows the default grey.
/// What the registration lists can rename and, when not [CatalogueKind]
/// in use, delete (유저 2026-11-28).
enum CatalogueKind { client, work, episode, part }

/// A client; [inUse]: a work has it (archived ones too) — it cannot be
/// deleted. Likewise for [WorkRow], [EpisodeRow] and [PartRow].
typedef ClientRow = ({
  int id,
  String name,
  int? closingDay,
  int? color,
  bool inUse,
});

typedef WorkRow = ({
  int id,
  String title,
  String currency,
  int? clientId,

  /// The work's own ARGB colour, null when none is set.
  int? color,

  /// The rate unit preselected when a rate of this work is typed, and
  /// the work's own seconds rounding — null follows the document's.
  RateUnit defaultRateUnit,
  SecondsRounding? rounding,
  bool inUse,
});

typedef EpisodeRow = ({int id, String number, String? title, bool inUse});

typedef PartRow = ({
  int id,
  String label,
  int? plannedCutCount,
  int cutCount,
  bool inUse,
});

/// Something on the calendar that is not work (유저 2026-11-28 — 아후레코,
/// a meeting): a day, an optional time of day in minutes, a title and a
/// note. [episodeId] ties it to an episode's timeline rows; null is a
/// global event. A global event with [rest] is a day off (유저
/// 2026-11-28) — the pace skips it like a rest weekday.
///
/// [card] (유저 2026-11-28 정정): the card (`PartGroup.key`) the event
/// belongs to, or null for an episode or global event.
typedef EventRow = ({
  int id,
  int? episodeId,
  String? card,
  DateTime date,
  int? timeMinutes,
  String title,
  String? note,
  bool rest,
});

typedef CutRow = ({
  int id,
  String number,

  /// The cut's scene (stored value: `1`, `12A`), null without scenes.
  String? scene,
  int? lengthMs,
  int? partId,
  int? sharedHeadCutId,
  String? sharedLabel,
  bool archived,
});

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
    required this.currency,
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
    this.pay,
    this.episodeRate,
    this.ownRate,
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
  });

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
  final String currency;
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

  /// Pay including paid retakes, or null when it cannot be computed yet.
  final int? pay;

  /// The rate of the task's episode for its stage (유저 2026-12-01: the
  /// one typed when registering, and on the card), and the task's own
  /// when it has one — [rate] is the one in force.
  final Rate? episodeRate;
  final Rate? ownRate;
  Rate? get rate => ownRate ?? episodeRate;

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
          currency == o.currency &&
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
          pay == o.pay &&
          episodeRate == o.episodeRate &&
          ownRate == o.ownRate &&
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
  /// the same key (`CatalogueStore._unitKeySql`).
  String get unitKey =>
      sharedHeadCutId == null ? 't$id' : 'h$stageId:$sharedHeadCutId';

  /// The rows that make one schedule unit share this key: a part × stage;
  /// the "no part" cuts of an episode × stage; or the items of an episode
  /// × stage.
  String get groupKey => itemId != null
      ? 'items:$episodeId:$stageId'
      : partId == null
      ? 'nopart:$episodeId:$stageId'
      : 'part:$partId:$stageId';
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

/// The name the views use for a schedule unit.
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
  String get currency => _first.currency;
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

  /// Sum of computable pay, in [currency].
  int get pay => tasks.fold(0, (a, t) => a + (t.pay ?? 0));

  /// The card's rate: its episode's for the stage (every card of the
  /// episode × stage shares it); null when none is set. A task may have
  /// its own over it ([TaskRow.ownRate]).
  Rate? get rate => _first.episodeRate;

  /// Tasks whose pay cannot be computed yet.
  int get unpriced => tasks.where((t) => t.pay == null).length;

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
    final da = a.dueAt;
    final db = b.dueAt;
    if (da != db) {
      if (da == null) return 1;
      if (db == null) return -1;
      final c = da.compareTo(db);
      if (c != 0) return c;
    }
    return order[a]!.compareTo(order[b]!);
  });
  return groups;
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

/// Which end a pace counts down to.
enum PaceEnd {
  /// The user's planned finish, falling back to the deadline.
  plan('plan'),

  /// The production deadline.
  due('due');

  const PaceEnd(this.dbName);

  final String dbName;

  static PaceEnd fromDb(String s) => values.firstWhere((v) => v.dbName == s);
}

/// How fast a group must go: [remaining] open cuts over [workDays] working
/// days, from today (or the planned start, if later) to the end day
/// inclusive, skipping rest weekdays.
class Pace {
  const Pace({
    required this.remaining,
    required this.workDays,
    required this.startsLater,
    required this.end,
    this.restToday = false,
    this.outsidePlan = false,
  });

  /// Cuts not yet handed over (received, in progress, retake).
  final int remaining;

  /// Working days left, today and the end day included. 0 when the end
  /// day has passed or every day left is a rest day.
  final int workDays;

  /// True when the planned start is after today.
  final bool startsLater;

  /// The end the pace counts to.
  final DateTime end;

  /// True when today is a rest weekday or a day off.
  final bool restToday;

  /// True when today falls between the plan's spans (유저 2026-11-29): a
  /// later span is still to come, so today asks nothing.
  final bool outsidePlan;

  /// Cuts per working day, or null when no working day is left.
  double? get perDay => workDays == 0 ? null : remaining / workDays;

  /// True when cuts remain and no working day is left.
  bool get behind => remaining > 0 && workDays == 0;

  /// What today asks for: the per-day pace; 0 before the planned start or
  /// on a rest day; everything left once no working day remains.
  double get today => startsLater || restToday || outsidePlan
      ? 0
      : (perDay ?? remaining.toDouble());
}

/// A run of calendar days off, both ends included. Dates are compared by
/// their year, month and day only.
class DaysOff {
  DaysOff(DateTime start, [DateTime? end])
    : start = _date(start),
      end = _date(end ?? start) {
    if (this.end.isBefore(this.start)) {
      throw ArgumentError('Days off cannot end before they start.');
    }
  }

  final DateTime start;
  final DateTime end;

  bool contains(DateTime date) {
    final d = _date(date);
    return !d.isBefore(start) && !d.isAfter(end);
  }

  static DateTime _date(DateTime t) => DateTime.utc(t.year, t.month, t.day);
}

/// Whether the (local) date [d] is a day off — the one judgment for every
/// count of working days: a rest weekday ([DateTime.weekday], 1 = Monday
/// … 7 = Sunday), a day in [daysOff], or a public holiday when
/// [isHoliday] is given (the user chose to rest on holidays).
bool isRestDay(
  DateTime d, {
  Set<int> restWeekdays = const {},
  Iterable<DaysOff> daysOff = const [],
  bool Function(DateTime date)? isHoliday,
}) =>
    restWeekdays.contains(d.weekday) ||
    daysOff.any((r) => r.contains(d)) ||
    (isHoliday?.call(d) ?? false);

/// The pace for [group] as of [now], or null when it has no end date.
/// Days count from the planned start (else the production kickoff) if
/// later than today, to the planned end (else the deadline) — or always
/// to the deadline with [PaceEnd.due].
/// Days off ([isRestDay]) are skipped when counting days.
/// With plan spans ([PartGroup.planSpans], 유저 2026-11-29) and
/// [PaceEnd.plan], the days are those left in every span: today asks
/// nothing outside them ([Pace.outsidePlan]) until the last has passed.
Pace? paceFor(
  PartGroup group,
  DateTime now, {
  int dayStartMinutes = 0,
  Set<int> restWeekdays = const {},
  Iterable<DaysOff> daysOff = const [],
  bool Function(DateTime date)? isHoliday,
  PaceEnd endAt = PaceEnd.plan,
}) {
  bool off(DateTime d) => isRestDay(
    d,
    restWeekdays: restWeekdays,
    daysOff: daysOff,
    isHoliday: isHoliday,
  );

  DateTime dateOf(DateTime t) {
    final d = dayRange(t, dayStartMinutes).start;
    return DateTime.utc(d.year, d.month, d.day);
  }

  final today = dateOf(now);
  final remaining = unitCount(group.tasks.where((t) => t.status.isOpen));

  // The plan's spans (유저 2026-11-29).
  final spans = endAt == PaceEnd.plan ? group.planSpans : const <PlanSpan>[];
  if (spans.isNotEmpty) {
    return _spanPace(spans, remaining, today, dateOf, off);
  }

  final endTime = switch (endAt) {
    PaceEnd.plan => group.planEndAt ?? group.dueAt,
    PaceEnd.due => group.dueAt,
  };
  if (endTime == null) return null;
  // The user's own start; without one, when production work began.
  final planStart = group.planStartAt ?? group.kickoffAt;
  final startsLater = planStart != null && dateOf(planStart).isAfter(today);
  final from = startsLater ? dateOf(planStart) : today;
  final to = dateOf(endTime);
  var workDays = 0;
  for (var d = from; !d.isAfter(to); d = d.add(const Duration(days: 1))) {
    if (!off(d)) workDays++;
  }
  return Pace(
    remaining: remaining,
    workDays: workDays,
    startsLater: startsLater,
    end: endTime,
    restToday: off(today),
  );
}

/// [paceFor] over plan spans: the working days left in all of them, a day
/// in two overlapping spans counted once; between spans today asks
/// nothing ([Pace.outsidePlan]).
Pace _spanPace(
  List<PlanSpan> spans,
  int remaining,
  DateTime today,
  DateTime Function(DateTime t) dateOf,
  bool Function(DateTime d) off,
) {
  final days = <DateTime>{};
  var inToday = false;
  DateTime? first;
  var last = spans.first.end;
  for (final s in spans) {
    final from = dateOf(s.start);
    final to = dateOf(s.end);
    if (first == null || from.isBefore(first)) first = from;
    if (s.end.isAfter(last)) last = s.end;
    if (!today.isBefore(from) && !today.isAfter(to)) inToday = true;
    for (
      var d = from.isBefore(today) ? today : from;
      !d.isAfter(to);
      d = d.add(const Duration(days: 1))
    ) {
      if (!off(d)) days.add(d);
    }
  }
  return Pace(
    remaining: remaining,
    workDays: days.length,
    startsLater: first!.isAfter(today),
    end: last,
    restToday: off(today),
    outsidePlan: !inToday && days.isNotEmpty,
  );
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

/// The user's usual speed for one stage name (LO, 원화 …): cuts handed over
/// in the recent window divided by the working days in it.
class UsualPace {
  const UsualPace({
    required this.stageName,
    required this.cuts,
    required this.workDays,
  });

  final String stageName;
  final int cuts;
  final int workDays;

  /// Cuts per working day, or null with no working day in the window.
  double? get perDay => workDays == 0 ? null : cuts / workDays;
}

/// How a needed pace compares with the usual one.
enum PaceLevel {
  /// No usual pace to compare with (no history yet).
  unknown,

  /// At or below the usual pace.
  ok,

  /// Above the usual pace (yellow).
  tight,

  /// Above 1.5 × the usual pace (red).
  over,
}

/// Compares a [needed] cuts-per-day with the [usual] one: above usual is
/// [PaceLevel.tight], above 1.5 × usual is [PaceLevel.over]. Behind
/// (no working day left with cuts remaining) is always over.
PaceLevel paceLevel(Pace pace, double? usual) {
  if (pace.behind) return PaceLevel.over;
  final needed = pace.perDay;
  if (needed == null || pace.remaining == 0) return PaceLevel.ok;
  if (usual == null || usual <= 0) return PaceLevel.unknown;
  if (needed > usual * 1.5) return PaceLevel.over;
  if (needed > usual) return PaceLevel.tight;
  return PaceLevel.ok;
}

/// Working days in local `[from, to]` (both dates included), skipping
/// days off ([isRestDay]).
int workDaysBetween(
  DateTime from,
  DateTime to, {
  Set<int> restWeekdays = const {},
  Iterable<DaysOff> daysOff = const [],
  bool Function(DateTime date)? isHoliday,
}) {
  var n = 0;
  for (
    var d = DateTime.utc(from.year, from.month, from.day);
    !d.isAfter(DateTime.utc(to.year, to.month, to.day));
    d = d.add(const Duration(days: 1))
  ) {
    if (!isRestDay(
      d,
      restWeekdays: restWeekdays,
      daysOff: daysOff,
      isHoliday: isHoliday,
    )) {
      n++;
    }
  }
  return n;
}

/// A stage's speeds: recent (the last weeks, a setting) and overall
/// (since its first handed-over cut).
class StagePace {
  const StagePace({
    required this.stageName,
    required this.recent,
    required this.overall,
  });

  final String stageName;
  final UsualPace recent;
  final UsualPace overall;
}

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
