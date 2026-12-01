/// Registering cuts in one go: what the register screen collects, and the
/// writes that turn it into a part, cuts and tasks.
library;

import '../models/catalogue.dart';
import '../models/cut_numbers.dart';
import '../models/number_style.dart';
import '../services/catalogue_store.dart';

/// The cut grid before it is saved. Cells are a numbered run plus cuts
/// added by name; any cell can be renamed, left out (missing number),
/// split into lettered cuts, or paired with another as a shared cut.
/// A shared pair stays two cuts — it is only marked as one.
class CutDraft {
  CutDraft({
    this.start = 1,
    this.count = 100,
    this.prefix = 'C',
    this.width = 3,
    this.scene,
  });

  /// The scene these cuts are of (유저 2026-11-29: `S1`, as typed), for a
  /// work with scenes; one draft per scene block. Null: no scene.

  final String? scene;
  int start;
  int count;
  final String prefix;
  final int width;

  /// Cuts added one by one, by name, after the run.
  final extras = <String>[];

  /// Cell → the name the user gave it.
  final renames = <String, String>{};

  /// Missing numbers (결번), kept on the grid crossed out.
  final removed = <String>{};

  /// First cell → second cell of a shared pair (겸용).
  final shared = <String, String>{};

  String number(int n) => '$prefix${n.toString().padLeft(width, '0')}';

  /// Cell ids in the one cut order ([sortedByCutNumber]) of their names
  /// ([nameOf]): the run and the added or renamed cuts by number, then added names that are not numbers in the
  /// order they were added.
  List<String> get cells => sortedByCutNumber(
    [
      ...cutNumberRun(start: start, count: count, prefix: prefix, width: width),
      for (final e in extras)
        if (!_inRun(e)) e,
    ],
    // By the name a cell shows: a renamed cell moves to its new place.
    nameOf,
    (prefix: prefix, digits: width),
  );

  bool _inRun(String id) {
    final m = RegExp(r'^(\D*)(\d+)$').firstMatch(id);
    if (m == null || m[1] != prefix || m[2]!.length != width) return false;
    final n = int.parse(m[2]!);
    return n >= start && n < start + count;
  }

  /// What the user named a cell (as typed), or the cell itself.
  String nameOf(String id) => renames[id] ?? id;

  /// The notation the grid is in.
  NumberStyle get style => (prefix: prefix, digits: width);

  /// A cell's number as the store will keep it: its value (`C012` → 12).
  String valueOf(String id) => parseCutInput(nameOf(id), style);

  /// A cell's number as the screens show it: the value in the notation
  /// (12 → `C012`; a name such as BANK1 as it is).
  String shown(String id) => shownNumber(valueOf(id), style);

  /// How many cuts will be saved.
  int get total => cells.where((c) => !removed.contains(c)).length;

  /// Cells whose name is used twice on the grid or already [taken]; names
  /// (and [taken], as the screens show them) are compared by [key] — by default their values in the default cut
  /// style (`C012` and `12` are one); the store compares in the
  /// document's style (`CatalogueStore.cutKey`).
  Set<String> clashes([
    Set<String> taken = const {},
    String Function(String name) key = _defaultKey,
  ]) {
    final seen = <String, String>{};
    final out = <String>{};
    final takenKeys = {for (final t in taken) key(t)};
    for (final c in cells) {
      if (removed.contains(c)) continue;
      final n = key(nameOf(c));
      if (takenKeys.contains(n)) out.add(c);
      final other = seen[n];
      if (other != null) out.addAll([c, other]);
      seen[n] = c;
    }
    return out;
  }

  /// The other cell of [id]'s shared pair, if any.
  String? partner(String id) {
    if (shared.containsKey(id)) return shared[id];
    for (final e in shared.entries) {
      if (e.value == id) return e.key;
    }
    return null;
  }

  /// What a cell shows: its name; the first of a shared pair shows the
  /// pair (`C004-005`).
  String label(String id) {
    final tail = shared[id];
    return tail == null ? shown(id) : sharedCutNumber(shown(id), shown(tail));
  }

  /// Adds a cut by name at the end. False if the name is empty.
  bool add(String name) {
    final n = name.trim();
    if (n.isEmpty) return false;
    extras.add(n);
    return true;
  }

  /// Adds the cuts [first] to [last] (either way round) as blocks in this
  /// draft's notation, skipping numbers already there. Returns how many
  /// were added.
  int addRange(int first, int last) {
    final (lo, hi) = first <= last ? (first, last) : (last, first);
    if (lo < 0 || hi - lo >= maxCutRange) return 0;
    final have = {for (final c in cells) valueOf(c)};
    var n = 0;
    for (var i = lo; i <= hi; i++) {
      final name = number(i);
      if (have.add(parseCutInput(name, style))) {
        extras.add(name);
        n++;
      }
    }
    return n;
  }

  /// Takes [ids] off the list for good: their names and shared pairs go
  /// with them (a cell of the numbered run is marked removed instead).
  void delete(Iterable<String> ids) {
    for (final id in ids.toList()) {
      if (!extras.remove(id)) removed.add(id);
      renames.remove(id);
      shared.remove(id);
      shared.removeWhere((_, v) => v == id);
    }
  }

  void rename(String id, String name) {
    final n = name.trim();
    if (n.isEmpty || n == id) {
      renames.remove(id);
    } else {
      renames[id] = n;
    }
  }

  /// Takes [picked] out, or puts them back when all were out.
  void toggleRemoved(Iterable<String> picked) {
    final all = picked.every(removed.contains);
    for (final n in picked) {
      all ? removed.remove(n) : removed.add(n);
    }
  }

  /// Two picked cells can be paired; one paired cell can be unpaired.
  bool canShare(List<String> picked) =>
      (picked.length == 2 && picked.every((p) => partner(p) == null)) ||
      (picked.length == 1 && partner(picked.first) != null);

  void toggleShared(List<String> picked) {
    if (picked.length == 1) {
      final p = picked.first;
      shared.remove(p);
      shared.removeWhere((_, v) => v == p);
    } else if (picked.length == 2) {
      final order = cells;
      final p = [...picked]
        ..sort((a, b) => order.indexOf(a).compareTo(order.indexOf(b)));
      shared[p.first] = p.last;
    }
  }
}

/// Everything the register screen asks for. The client, work and
/// episode are picked (or made) before this.
class RegistrationDraft {
  RegistrationDraft({
    required this.workId,
    required this.episodeId,
    this.partLabel,
    required this.stages,
    required this.cuts,
    this.kickoffAt,
    this.dueAt,
    this.schedules = const {},
    this.rates = const {},
  });

  final int workId;
  final int episodeId;

  /// The rate typed on a stage's line (유저 2026-12-01), by stage name:
  /// the episode's rate for that stage (`CatalogueStore.setEpisodeRate`)
  /// — every cut of the episode in that stage is paid by it, those
  /// registered before too. A stage missing here keeps the rate it has.
  final Map<String, Rate> rates;

  /// Free text; an existing part of that label is reused; empty or null
  /// leaves the cuts outside any part.
  final String? partLabel;

  /// Stage names to make work for, in order.
  final List<String> stages;
  final CutDraft cuts;
  final DateTime? kickoffAt;
  final DateTime? dueAt;

  /// Each stage's own production start and deadline (LO and 原画 rarely
  /// share them), by stage name; a stage missing here, or a date left
  /// null, takes [kickoffAt] / [dueAt].
  final Map<String, ({DateTime? kickoffAt, DateTime? dueAt})> schedules;

  DateTime? kickoffOf(String stage) => schedules[stage]?.kickoffAt ?? kickoffAt;
  DateTime? dueOf(String stage) => schedules[stage]?.dueAt ?? dueAt;
}

/// What registering does with one cell of the grid ([registrationPreview]).
sealed class CellPlan {
  const CellPlan();
}

/// A cut the episode does not have: made, with every picked stage.
class CellNew extends CellPlan {
  const CellNew();
}

/// A cut the episode already has (유저 2026-11-29: the same cut takes
/// another stage's work — 作監 and 原画 both): reused as it is, in its own
/// part, and given the picked stages it lacks, [stages].
class CellReuse extends CellPlan {
  const CellReuse(this.cutId, this.stages);

  final int cutId;
  final List<String> stages;
}

/// Nothing to add — [register] skips it: the cut already has every
/// picked stage, or its name is on the grid twice ([twice]).
class CellClash extends CellPlan {
  const CellClash({required this.twice});

  final bool twice;
}

/// Each saved cell of [cuts] (missing numbers left out) and what
/// registering [stages] in [episodeId] would do with it. Names are
/// matched by value in the document's style (`CatalogueStore.cutKey`).
Map<String, CellPlan> registrationPreview(
  CatalogueStore store, {
  required int episodeId,
  required CutDraft cuts,
  required List<String> stages,
}) {
  final key = store.cutKeys();
  final idOf = {
    for (final c in store.cuts(episodeId))
      _identity(c.scene, key(c.number)): c.id,
  };
  final scene = store.sceneKey(cuts.scene);
  final twice = cuts.clashes(const {}, key);
  final have = store.cutStageNames(idOf.values);
  return {
    for (final c in cuts.cells)
      if (!cuts.removed.contains(c))
        c: twice.contains(c)
            ? const CellClash(twice: true)
            : switch (idOf[_identity(scene, key(cuts.nameOf(c)))]) {
                null => const CellNew(),
                final id => switch ([
                  for (final s in stages)
                    if (!have[id]!.contains(s)) s,
                ]) {
                  [] => const CellClash(twice: false),
                  final add => CellReuse(id, add),
                },
              },
  };
}

/// What [register] did: the new task ids, and the cells it left out
/// ([CellClash]) by the names the user gave them.
typedef Registered = ({List<int> tasks, List<String> skipped});

/// Saves [d]: the part, the new cuts, a task per cut and stage it lacks,
/// the shared pairs, and the kickoff and deadline. A cut the episode
/// already has is reused in its own part ([CellReuse]). A clashing cell
/// ([CellClash]) is skipped and the rest saved (유저 2026-11-29); the
/// skipped names come back for the screen to mention.
///
/// One write: all of it or, when it throws, none.
Registered register(CatalogueStore store, RegistrationDraft d) =>
    store.batch(() => _register(store, d));

Registered _register(CatalogueStore store, RegistrationDraft d) {
  if (d.stages.isEmpty) throw ArgumentError('No stage picked.');
  final ep = d.episodeId;
  final plan = registrationPreview(
    store,
    episodeId: ep,
    cuts: d.cuts,
    stages: d.stages,
  );
  final skipped = [
    for (final MapEntry(key: c, value: p) in plan.entries)
      if (p is CellClash) d.cuts.nameOf(c),
  ];
  final fresh = [
    for (final MapEntry(key: c, value: p) in plan.entries)
      if (p is CellNew) c,
  ];

  // Cards (part × stage, by stage name) that have work already: they keep
  // their dates unless this registration gives some.
  final before = store.cuts(ep);
  final partOfCut = {for (final c in before) c.id: c.partId};
  final cardsBefore = <(int?, String)>{
    for (final MapEntry(key: cut, value: names)
        in store.cutStageNames(partOfCut.keys).entries)
      for (final n in names) (partOfCut[cut], n),
  };

  final label = d.partLabel?.trim() ?? '';
  final partId = label.isEmpty
      ? null
      : store
                .parts(ep)
                .where((p) => p.label == label)
                .map((p) => p.id)
                .firstOrNull ??
            store.addPart(ep, label, plannedCutCount: fresh.length);
  final added = store
      .addCuts(
        ep,
        [for (final c in fresh) d.cuts.nameOf(c)],
        partId: partId,
        scene: d.cuts.scene,
      )
      .added;
  for (final id in added) {
    partOfCut[id] = partId;
  }
  final key = store.cutKeys();
  final idOf = {
    for (final c in store.cuts(ep)) _identity(c.scene, key(c.number)): c.id,
  };
  final scene = store.sceneKey(d.cuts.scene);
  final cellId = {
    for (final c in plan.keys) c: idOf[_identity(scene, key(d.cuts.nameOf(c)))],
  };

  final tasks = <int>[];
  final cutOfTask = <int, int>{};
  final tasksOf = <String, List<int>>{};
  final stageIdOf = <String, int>{};
  for (final name in d.stages) {
    final found = store.stages(d.workId).where((s) => s.name == name);
    final stage = stageIdOf[name] = found.isEmpty
        ? store.addStage(d.workId, name)
        : found.first.id;
    final cuts = [
      ...added,
      for (final p in plan.values)
        if (p is CellReuse && p.stages.contains(name)) p.cutId,
    ];
    if (d.rates[name] case final rate?) store.setEpisodeRate(ep, stage, rate);
    final own = tasksOf[name] = <int>[];
    for (final cut in cuts) {
      final task = store.addTask(stage, cutId: cut);
      cutOfTask[task] = cut;
      own.add(task);
    }
    tasks.addAll(own);
  }
  for (final MapEntry(key: a, value: b) in d.cuts.shared.entries) {
    if (plan[a] is CellClash || plan[b] is CellClash) continue;
    final ia = cellId[a];
    final ib = cellId[b];
    if (ia != null && ib != null) store.linkSharedCuts([ia, ib]);
  }
  // Each stage's own dates: on each part × stage that got work, or on each
  // new task of a cut outside a part. A card that had work keeps the dates
  // this registration leaves blank.
  for (final name in d.stages) {
    final stage = stageIdOf[name]!;
    final given = (kickoff: d.kickoffOf(name), due: d.dueOf(name));
    final mine = tasksOf[name]!;
    final parts = <int>{};
    for (final t in mine) {
      final part = partOfCut[cutOfTask[t]];
      if (part != null) {
        parts.add(part);
        continue;
      }
      store.setTaskKickoff(t, given.kickoff ?? store.clock());
      if (given.due case final due?) store.setTaskDue(t, due);
    }
    for (final part in parts) {
      if (cardsBefore.contains((part, name))) {
        if (given.kickoff case final k?) store.setPartKickoff(part, stage, k);
        if (given.due case final due?) store.setPartDue(part, stage, due);
      } else {
        store.setPartSchedule(
          part,
          stage,
          kickoffAt: given.kickoff ?? store.clock(),
          dueAt: given.due,
        );
      }
    }
  }
  return (tasks: tasks, skipped: skipped);
}

/// Registering work that is not per cut (유저 2026-11-29): the named
/// items of one stage in one episode — 콘티 (A파트 콘티 · B파트 콘티), the
/// characters of 캐릭터디자인.
/// One line of an [ItemDraft]: the item's name, and its own rate and memo
/// when the register screen gives them (유저 2026-11-29).
class ItemEntry {
  const ItemEntry(this.label, {this.rate, this.memo});

  final String label;

  /// The task's own rate, over the episode's for the stage.
  final Rate? rate;
  final String? memo;
}

class ItemDraft {
  ItemDraft({
    required this.workId,
    required this.episodeId,
    required this.stage,
    required this.items,
    this.kickoffAt,
    this.dueAt,
  });

  final int workId;
  final int episodeId;

  /// The stage's name; made (as an item stage) when the work lacks it.
  final String stage;

  /// One item per line, in order; blank names are left out.
  final List<ItemEntry> items;
  final DateTime? kickoffAt;
  final DateTime? dueAt;
}

/// Saves [d]: an item and its task per entry, each with the kickoff
/// (today when none), deadline, and the entry's own rate and memo. A label the episode × stage already
/// has with work, or that comes twice, is skipped and named back; an
/// existing item without work is given it.
Registered registerItems(CatalogueStore store, ItemDraft d) => store.batch(() {
  final found = store.stages(d.workId).where((s) => s.name == d.stage);
  final stage = found.isEmpty
      ? store.addStage(d.workId, d.stage)
      : found.first.id;
  if (found.isEmpty) store.setStageKind(stage, StageKind.item);
  final have = {for (final i in store.items(d.episodeId, stage)) i.label: i};
  final seen = <String>{};
  final tasks = <int>[];
  final skipped = <String>[];
  for (final entry in d.items) {
    final label = entry.label.trim();
    if (label.isEmpty) continue;
    final known = have[label];
    if (!seen.add(label) || (known?.hasWork ?? false)) {
      skipped.add(label);
      continue;
    }
    final item = known?.id ?? store.addItem(d.episodeId, stage, label);
    final task = store.addTask(
      stage,
      itemId: item,
      dueAt: d.dueAt,
      rate: entry.rate,
    );
    if (entry.memo case final memo?) store.setTaskNote(task, memo);
    store.setTaskKickoff(task, d.kickoffAt ?? store.clock());
    tasks.add(task);
  }
  return (tasks: tasks, skipped: skipped);
});

/// A cut of an episode: its scene (stored value, or none) and number.
String _identity(String? scene, String number) => '${scene ?? ''}|$number';

String _defaultKey(String name) => parseCutInput(name, defaultCutStyle);
