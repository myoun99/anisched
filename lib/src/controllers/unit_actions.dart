/// What the actions on cards and picked tasks write: a card's schedule,
/// deadline and estimate, holds (대기), pulling work (引き上げ), a bundle's
/// names, decided here so the widgets only ask and show.
library;

import '../models/catalogue.dart';
import '../models/progress.dart';
import '../services/catalogue_store.dart';
import 'registration.dart';

/// Where a unit's deadline lives: the part × stage, or each task's own
/// (loose cuts, a storyboard).
List<DueTarget> dueTargets(PartGroup g) => g.kind == GroupKind.part
    ? [DueTarget.part(g.partId!, g.stageId)]
    : [for (final t in g.tasks) DueTarget.task(t.id)];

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

/// [g]'s production schedule: its kickoff and deadline.
void scheduleUnit(
  CatalogueStore store,
  PartGroup g,
  DateTime kickoff,
  DateTime due,
) {
  final k = startOfDay(kickoff);
  final d = endOfDay(due);
  if (g.kind == GroupKind.part) {
    store.setPartSchedule(g.partId!, g.stageId, kickoffAt: k, dueAt: d);
  } else {
    for (final t in g.tasks) {
      store
        ..setTaskKickoff(t.id, k)
        ..setTaskDue(t.id, d);
    }
  }
}

/// [g]'s production start (착수) alone.
void kickOffUnit(CatalogueStore store, PartGroup g, DateTime kickoff) {
  final k = startOfDay(kickoff);
  if (g.kind == GroupKind.part) {
    store.setPartKickoff(g.partId!, g.stageId, k);
  } else {
    for (final t in g.tasks) {
      store.setTaskKickoff(t.id, k);
    }
  }
}

/// A new deadline for [g]: a new round — it was extended (2차 …), or the
/// 1st when there was none.
void extendUnitDue(CatalogueStore store, PartGroup g, DateTime due) {
  for (final target in dueTargets(g)) {
    store.extendDue(target, due);
  }
}

/// Corrects one round of [g]'s deadline.
void editUnitRevision(
  CatalogueStore store,
  PartGroup g,
  int revision,
  DateTime due,
) {
  for (final target in dueTargets(g)) {
    store.editDueRevision(target, revision, due);
  }
}

/// [g]'s estimate as one stretch, for a card with none.
void planUnit(CatalogueStore store, PartGroup g, DateTime start, DateTime end) {
  final (a, b) = wholeDays(start, end);
  if (g.kind == GroupKind.part) {
    store.setPartPlan(g.partId!, g.stageId, start: a, end: b);
  } else {
    for (final t in g.tasks) {
      store.setTaskPlan(t.id, start: a, end: b);
    }
  }
}

/// A hold to write: whole parts (so cuts added later follow) and loose
/// tasks, put on hold or — when every picked open task already waits —
/// taken off.
class HoldPlan {
  const HoldPlan({
    required this.release,
    required this.parts,
    required this.loose,
  });

  /// Takes the hold off instead of putting it on.
  final bool release;

  /// Parts whose every open task is picked: (part, stage, its open tasks).
  final List<({int partId, int stageId, List<int> taskIds})> parts;

  /// Picked open tasks outside those parts.
  final Set<int> loose;

  bool get isEmpty => parts.isEmpty && loose.isEmpty;

  /// Plans a hold for [picked] over the units in [groups]. Done or handed
  /// tasks never wait, so they are left out.
  factory HoldPlan.of(Iterable<PartGroup> groups, Iterable<TaskRow> picked) {
    final open = [
      for (final t in picked)
        if (t.status.isOpen) t,
    ];
    final ids = {for (final t in open) t.id};
    final loose = {...ids};
    final parts = <({int partId, int stageId, List<int> taskIds})>[];
    for (final g in groups) {
      if (g.kind != GroupKind.part) continue;
      final own = [
        for (final t in g.tasks)
          if (t.status.isOpen) t.id,
      ];
      if (own.isEmpty || !own.every(ids.contains)) continue;
      parts.add((partId: g.partId!, stageId: g.stageId, taskIds: own));
      loose.removeAll(own);
    }
    return HoldPlan(
      release: open.isNotEmpty && open.every((t) => t.waiting),
      parts: parts,
      loose: loose,
    );
  }

  /// Writes the plan. Taking a hold off clears its reason and expected
  /// day in the store, whatever is passed.
  void apply(CatalogueStore store, {String? reason, DateTime? until}) {
    for (final p in parts) {
      store.setPartWaiting(
        p.partId,
        p.stageId,
        waiting: !release,
        reason: reason,
        until: until,
      );
      // The part's setting decides; drop the cuts' own.
      store.followPartWaiting(p.taskIds);
    }
    if (loose.isNotEmpty) {
      store.setWaitingMany(
        loose,
        waiting: !release,
        reason: reason,
        until: until,
      );
    }
  }
}

/// Pulling picked work off the user, or bringing it back when every
/// picked task is already pulled.
({bool back, List<int> ids}) planHandOff(Iterable<TaskRow> picked) {
  final list = picked.toList();
  final back = list.isNotEmpty && list.every((t) => t.handedOff);
  return (
    back: back,
    ids: [
      for (final t in list)
        if (t.handedOff == back) t.id,
    ],
  );
}

/// What the edit dialog saves for a bundle: its client, work title,
/// episode number and subtitle, and part label (null: no part).
typedef BundleEdit = ({
  int? clientId,
  String workTitle,
  String episodeNumber,
  String? episodeTitle,
  String? partLabel,
});

/// Whether [picked] tasks are one bundle — one work, episode and part
/// (stages may differ) — so they can be edited together.
bool oneBundle(Iterable<TaskRow> picked) {
  final keys = {for (final t in picked) (t.workId, t.episodeId, t.partId)};
  return keys.length == 1;
}

/// Writes [e] for the bundle of [t]: the work's client and title (every
/// episode of it), the episode's number and subtitle, the part's label.
void applyBundleEdit(CatalogueStore store, TaskRow t, BundleEdit e) {
  store
    ..setWorkClient(t.workId, e.clientId)
    ..renameWork(t.workId, e.workTitle)
    ..renameEpisode(t.episodeId, e.episodeNumber, title: e.episodeTitle);
  if (t.partId case final part? when e.partLabel != null) {
    store.renamePart(part, e.partLabel!);
  }
}

/// What adding the cuts [names] to card [g] would do with each, as the
/// register screen judges it ([registrationPreview], one stage — [g]'s):
/// a new cut, a cut the episode has that takes [g]'s stage ([CellReuse]),
/// or one that has it already ([CellClash]). Keyed by the names.
Map<String, CellPlan> unitAddPreview(
  CatalogueStore store,
  PartGroup g,
  List<String> names, {
  String? scene,
}) => registrationPreview(
  store,
  episodeId: g.episodeId,
  cuts: _draftOf(names, scene),
  stages: [g.stageName],
);

/// Adds the cuts [names] to card [g] by the register screen's rule
/// ([register], 유저 2026-11-29): a new cut joins [g]'s part, if any; a cut
/// the episode has takes [g]'s stage where it lies; one that has it
/// already is skipped. New work keeps the card's dates — a part's follow
/// the part's own; loose cuts get [g]'s deadline and start on each task.
/// With [scene] (`S1`), the cuts of that scene, for a work with scenes.
Registered addCutsToUnit(
  CatalogueStore store,
  PartGroup g,
  List<String> names, {
  String? scene,
}) {
  if (g.kind == GroupKind.items) {
    throw ArgumentError.value(g.key, 'g', 'an items card has no cuts');
  }
  final loose = g.kind == GroupKind.noPart;
  return register(
    store,
    RegistrationDraft(
      workId: g.workId,
      episodeId: g.episodeId,
      partLabel: g.partLabel,
      stages: [g.stageName],
      cuts: _draftOf(names, scene),
      kickoffAt: loose ? g.kickoffAt : null,
      dueAt: loose ? g.dueAt : null,
    ),
  );
}

/// [names] as a grid with no numbered run: each name its own cell.
CutDraft _draftOf(List<String> names, String? scene) {
  final d = CutDraft(count: 0, scene: scene);
  names.forEach(d.add);
  return d;
}

/// The picked tasks' cuts, once each, in the order picked (storyboard
/// tasks have none).
List<int> pickedCuts(Iterable<TaskRow> picked) =>
    {for (final t in picked) ?t.cutId}.toList();

/// What 「겸용」 does for the picked cuts — the register screen's rule,
/// on a card now: picked cuts all of one shared group come apart
/// ([ShareAction.unlink]); two or more cuts of one episode are joined
/// ([ShareAction.link]); anything else, nothing (null).
enum ShareAction { link, unlink }

ShareAction? shareActionFor(List<TaskRow> picked) {
  if (picked.isEmpty || picked.any((t) => t.cutId == null)) return null;
  final heads = {for (final t in picked) t.sharedHeadCutId};
  if (heads.length == 1 && heads.single != null) return ShareAction.unlink;
  final oneEpisode = {for (final t in picked) t.episodeId}.length == 1;
  return oneEpisode && pickedCuts(picked).length >= 2 ? ShareAction.link : null;
}

/// Joins the picked cuts as shared, or takes their group apart.
void applyShare(CatalogueStore store, List<TaskRow> picked, ShareAction a) {
  final cuts = pickedCuts(picked);
  switch (a) {
    case ShareAction.link:
      store.linkSharedCuts(cuts);
    case ShareAction.unlink:
      for (final c in cuts) {
        store.unlinkSharedCut(c);
      }
  }
}

/// Brings cuts taken out ([CatalogueStore.removeCutIds]: missing
/// numbers, every stage of them) back.
void putBack(CatalogueStore store, List<int> cuts) {
  for (final c in cuts) {
    store.restore(ArchiveKind.cut, c);
  }
}
