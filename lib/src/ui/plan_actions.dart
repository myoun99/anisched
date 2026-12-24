import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/catalogue_controller.dart';
import '../controllers/chart_window.dart';
import '../controllers/registration.dart';
import '../controllers/unit_actions.dart';
import '../models/catalogue.dart';
import '../models/lanes.dart';
import '../models/number_style.dart';
import '../models/progress.dart';
import '../services/catalogue_store.dart';
import '../services/settings_store.dart';
import 'add_cuts.dart';
import 'bundle_editor.dart';
import 'client_chip.dart';
import 'delete_confirm.dart';
import 'due_button.dart';
import 'event_editor.dart';
import 'format.dart';
import 'hold.dart';
import 'item_lines.dart';
import 'names_window.dart';
import 'notice.dart';
import 'card_pick.dart';
import 'part_line.dart';
import 'pick_field.dart';
import 'stage_sets.dart';
import 'text/strings.dart';
import 'work_stages.dart';

/// Everything the user can do to the plan, once: the list, both charts,
/// the opened cards, the picked tasks' bar, the register screen and the
/// keys all call these. Each asks what it must (a dialog over [context]),
/// writes through [data] — one undo step — and says what happened. What
/// gets written is decided in controllers/ (unit_actions, registration).
class PlanActions {
  PlanActions({required this.data, required this.context, this.onFinished});

  /// Told of tasks just finished, before they are written (the timer on
  /// one of them stops).
  final void Function(Iterable<int> ids)? onFinished;

  final CatalogueController data;

  /// Where dialogs and notices open (the shell).
  final BuildContext context;

  /// [action] while the document can be written, else null (its button
  /// is off).
  T? when<T extends Object>(T action) => data.writable ? action : null;

  void undo() => data.undo();
  void redo() => data.redo();

  // ---- a card's dates ----------------------------------------------------

  /// The schedule chart's bar dropped: the production kickoff and deadline.
  void schedule(PartGroup g, DateTime kickoff, DateTime due) {
    data.write((s) => scheduleUnit(s, g, kickoff, due));
    _done(S.movedTo.f({'d': daysText(startOfDay(kickoff), startOfDay(due))}));
  }

  /// A deadline picked (D label, details or chart): a new round.
  void setDue(PartGroup g, DateTime due) =>
      data.write((s) => extendUnitDue(s, g, due));

  /// The production start (착수) picked in the details.
  void setKickoff(PartGroup g, DateTime kickoff) =>
      data.write((s) => kickOffUnit(s, g, kickoff));

  /// The rounds of a card's deadline (one target: a part or storyboard).
  Future<List<DueRevision>> revisions(PartGroup g) async {
    final reader = data.reader;
    final targets = dueTargets(g);
    if (reader == null || targets.length != 1) return const [];
    return reader.dueRevisions(targets.single);
  }

  /// Corrects one round of a card's deadline.
  void editRevision(PartGroup g, int revision, DateTime due) =>
      data.write((s) => editUnitRevision(s, g, revision, due));

  /// Drops one round of a card's deadline.
  void removeRevision(PartGroup g, int revision) => data.write((s) {
    for (final target in dueTargets(g)) {
      s.removeDueRevision(target, revision);
    }
  });

  /// Corrects when a cut's [take] was handed in.
  void setHandedIn(TaskRow t, int take, DateTime day) =>
      data.write((s) => s.setHandedInDay(t.id, day, take: take));

  // ---- the user's own estimate, and its lanes ----------------------------

  /// A stretch of [g]'s estimate, [start] to [end] (whole days), in
  /// [lane] when given.
  void addSpan(PartGroup g, DateTime start, DateTime end, {int? lane}) {
    final (a, b) = wholeDays(start, end);
    data.write((s) => s.addPlanSpan(g.key, a, b, lane: lane));
  }

  /// The cards [keys] planned by the document's one rule (its deadline,
  /// its usual speed, the lanes' room), one undo step; says where. Null:
  /// none was, else the first one's days.
  ({DateTime start, DateTime end})? placeInPlan(Iterable<String> keys) {
    var placed = const <String, PlanSpan>{};
    data.write((s) => placed = s.placeInPlan(keys));
    final first = placed.values.firstOrNull;
    if (first == null) return null;
    final (start, end) = (startOfDay(first.start), startOfDay(first.end));
    final over = placed.values.where((p) => p.lane == overflowPin).length;
    _done(
      placed.length == 1
          ? (over > 0
                ? S.placedOver.t
                : S.placedOn.f({'d': daysText(start, end)}))
          : [
              S.placedN.f({'n': placed.length}),
              if (over > 0) '${S.overflow.t} $over',
            ].join(' · '),
    );
    return (start: start, end: end);
  }

  /// Says what was just written, with its undo — while it is still the
  /// last thing written.
  void _done(String text) {
    final history = data.history;
    final at = history?.lastSeq;
    showNotice(
      context,
      text,
      key: const Key('done-snack'),
      action: history == null
          ? null
          : (
              label: S.undoDrop.t,
              onPressed: () {
                if (history.lastSeq == at) undo();
              },
              key: const Key('done-undo'),
            ),
    );
  }

  /// A stretch given new dates (its bar's end dragged, or picked): drawn
  /// at once.
  void moveSpan(int id, DateTime start, DateTime end) {
    data.drawDates('span:$id', start, end);
    final (a, b) = wholeDays(start, end);
    data.write((s) => s.updatePlanSpan(id, a, b), drawn: true);
    _landed('span:$id', a, b);
  }

  /// The cards [keys] taken off the plan: every stretch of theirs.
  void unplan(Iterable<String> keys) {
    final ids = [
      for (final g in data.groups)
        if (keys.contains(g.key))
          for (final s in g.planSpans) s.id,
    ];
    if (ids.isEmpty) return;
    data.write((s) => ids.forEach(s.deletePlanSpan));
    _done(S.offPlan.t);
  }

  void removeSpan(int id) => data.write((s) => s.deletePlanSpan(id));

  /// [bar] carried to [lane] and [start]..[end], drawn at once.
  void moveBar(Span bar, DateTime start, DateTime end, int lane) {
    final (a, b) = wholeDays(start, end);
    final dated = chartDay(a) != bar.start || chartDay(b) != bar.end;
    if (dated) data.drawDates(bar.key, a, b);
    data
      ..drawPin(bar.key, lane)
      ..write((s) {
        if (dated) s.updatePlanSpan(planSpanOf(bar.key), a, b);
        s.pinLane(bar.key, lane);
      }, drawn: true);
    _landed(bar.key, a, b);
  }

  /// [lane] for a new stretch; null (its own place) past the lanes.
  int? _lane(int lane) => lane < (data.lanes?.lanes ?? 0) ? lane : null;

  void _landed(String key, DateTime a, DateTime b) => _done(
    data.lanes?.overflow.contains(key) ?? false
        ? S.movedOver.t
        : S.movedTo.f({'d': daysText(a, startOfDay(b))}),
  );

  /// Empty days of a lane: asks which card they are for.
  Future<void> planInto(int lane, DateTime start, DateTime end) async {
    final now = data.clock();
    final g = await pickCard(
      context,
      title: S.workOn.f({'d': daysText(startOfDay(start), startOfDay(end))}),
      first: data.unplanned(now),
      groups: data.visible(now),
      now: now,
    );
    if (g == null || !context.mounted) return;
    addSpan(g, start, end, lane: _lane(lane));
    _done(S.placedOn.f({'d': daysText(startOfDay(start), startOfDay(end))}));
  }

  /// Every bar placed by the lanes' own rule again.
  void clearPins() => data.write((s) => s.clearLanePins());

  void addLane() => data.write((s) => s.addLane());

  /// A lane's edit window answered: a new name (blank: its number), or
  /// removal.
  void editLane(int lane, {String? name, bool remove = false}) =>
      data.write((s) => remove ? s.removeLane(lane) : s.renameLane(lane, name));

  // ---- the cards' order --------------------------------------------------

  /// A drag in the list or the schedule chart: [shownKeys] in their new
  /// order, drawn at once (no row drops back while the write is read).
  void reorder(List<String> shownKeys) {
    final order = data.drawOrder(shownKeys);
    data.write((s) => s.setGroupOrder(order), drawn: true);
  }

  /// Back to the order of the deadlines.
  void sortByDue() => data.write((s) => s.clearGroupOrder());

  // ---- events ------------------------------------------------------------

  /// A new event on [g]'s bar, on [day] (its empty day held).
  Future<void> newEvent(PartGroup g, DateTime day) async {
    final a = await showEventEditor(context, day: day);
    if (a is EventSave) addEvent(a, day, card: g.key);
  }

  /// A new event of no episode on [day] (a tap on the date
  /// ruler): a day off, or a dated note.
  Future<void> newRulerEvent(DateTime day) async {
    final a = await showEventEditor(context, day: day, global: true);
    if (a is EventSave) addEvent(a, day);
  }

  /// [what] on [day], and each day up to [to]: on [card] alone (its bar),
  /// or of no episode. Says so, with its undo.
  void addEvent(EventSave what, DateTime day, {DateTime? to, String? card}) {
    final (first, last) = (dateOf(day), dateOf(to ?? day));
    data.write((s) {
      for (
        var d = first;
        !d.isAfter(last);
        d = d.add(const Duration(days: 1))
      ) {
        s.addEvent(
          card: card,
          date: DateTime(d.year, d.month, d.day),
          timeMinutes: what.timeMinutes,
          title: what.title,
          note: what.note,
          rest: what.rest,
        );
      }
    });
    _done('${daysText(day, to ?? day)} · ${what.title}');
  }

  /// An event tapped: the same window edits or removes it.
  Future<void> editEvent(EventRow e) async {
    final a = await showEventEditor(
      context,
      day: e.date,
      existing: e,
      global: e.episodeId == null,
    );
    switch (a) {
      case EventSave():
        data.write(
          (s) => s.updateEvent(
            e.id,
            episodeId: e.episodeId,
            date: e.date,
            timeMinutes: a.timeMinutes,
            title: a.title,
            note: a.note,
            rest: a.rest,
          ),
        );
      case EventRemove():
        data.write((s) => s.deleteEvent(e.id));
      case null:
    }
  }

  // ---- tasks: the picked ones, or the ones given ---------------------------

  /// What an action is for: [tasks] (a card's, a cut's), else the picked
  /// ones — which are let go once it is done ([_after]).
  List<TaskRow> _for(List<TaskRow>? tasks) => tasks ?? data.picked;
  void _after(List<TaskRow>? tasks) {
    if (tasks == null) data.selection.clear();
  }

  /// Moves every picked task to [status].
  void setStatus(TaskStatus status) {
    if (!data.writable || data.selection.isEmpty) return;
    final n = cutUnits(data.picked).length;
    _setStatus(data.selection.ids, status);
    data.selection.clear();
    _done('${status.label} · $n cut');
  }

  void _setStatus(Set<int> ids, TaskStatus status) {
    if (status == TaskStatus.submitted) onFinished?.call(ids);
    data.write((s) => s.setStatusMany(ids, status));
  }

  /// [tasks] finished — or, when every one already is, back to work.
  /// [say]: with a notice and its undo.
  void finish(List<TaskRow> tasks, {bool say = false}) {
    final done = tasks.every((t) => t.status == TaskStatus.submitted);
    final ids = {
      for (final t in tasks)
        if (done || t.status != TaskStatus.submitted) t.id,
    };
    if (!data.writable || ids.isEmpty) return;
    _setStatus(ids, done ? TaskStatus.inProgress : TaskStatus.submitted);
    if (!say) return;
    final what = tasks.length == 1 || cutUnits(tasks).length == 1
        ? unitText(tasks)
        : '${cutUnits(tasks).length} cut';
    _done('${done ? S.undoDone.t : S.stSubmitted.t} · $what');
  }

  /// A finished cut came back: its next take.
  void retake(List<TaskRow> tasks) =>
      data.write((s) => s.requestRetake(tasks.first.id));

  void setNote(TaskRow t, String note) {
    if (note.trim() == (t.note ?? '')) return;
    data.write((s) => s.setTaskNote(t.id, note));
  }

  /// Puts the cuts of [tasks] in another part of their episode, or in none.
  Future<void> changePart(List<TaskRow> tasks) async {
    final reader = data.reader;
    if (!data.writable || reader == null) return;
    final t = tasks.first;
    final parts = await reader.parts(t.episodeId);
    if (!context.mounted) return;
    final to = await pickLine<int>(
      context,
      title: S.changePart.t,
      lines: [
        for (final p in parts)
          (
            value: p.id,
            word: S.partTitle.f({'p': p.label}),
            on: p.id == t.partId,
          ),
        (value: 0, word: S.noPart.t, on: t.partId == null),
      ],
    );
    if (to == null || to == (t.partId ?? 0)) return;
    data.write((s) => s.setCutsPart(pickedCuts(tasks), to == 0 ? null : to));
  }

  /// Joins the cut of [tasks] with others of its card as shared.
  Future<void> shareWith(List<TaskRow> tasks) async {
    final card = data.taskOf(tasks.first.id)?.$2;
    if (!data.writable || card == null) return;
    final to = await pickLine<int>(
      context,
      title: '${S.shared.t} · ${unitText(tasks)}',
      lines: [
        for (final u in cutUnits(card.tasks))
          if (u.first.cutId != null && !tasks.any((t) => t.id == u.first.id))
            (value: u.first.id, word: unitText(u), on: false),
      ],
    );
    final other = to == null ? null : data.taskOf(to)?.$1;
    if (other == null) return;
    data.write((s) => applyShare(s, [...tasks, other], ShareAction.link));
  }

  /// Puts [tasks] on hold, asking why and until when — or, when every open
  /// one already waits, takes them off. Whole parts are held as parts, so
  /// cuts added later follow.
  Future<void> toggleHold(List<TaskRow> tasks) async {
    final plan = HoldPlan.of(data.groups, tasks);
    if (!data.writable || plan.isEmpty) return;
    final note = plan.release ? null : await askHold(context);
    if (!plan.release && note == null) return;
    data.write(
      (store) => plan.apply(store, reason: note?.reason, until: note?.until),
    );
    data.selection.clear();
  }

  /// Takes the picked tasks off the user (work moved to someone else) at
  /// once, with an undo; picked tasks already pulled come back instead.
  void handOff([List<TaskRow>? tasks]) {
    final (:back, :ids) = planHandOff(_for(tasks));
    if (!data.writable || ids.isEmpty) return;
    data.write((store) => back ? store.undoHandOff(ids) : store.handOff(ids));
    _after(tasks);
    if (back) return;
    showNotice(
      context,
      '${S.dropped.t} · ${S.items.f({'n': ids.length})}',
      key: const Key('dropped-snack'),
      action: (
        label: S.undoDrop.t,
        onPressed: () => data.write((store) => store.undoHandOff(ids)),
        key: const Key('dropped-undo'),
      ),
    );
  }

  /// Puts the picked tasks away (보관) at once, with an undo; when every
  /// one is already put away (shown by the filter), brings them back —
  /// or says why not, when the same cut × stage is in work again.
  void archive([List<TaskRow>? tasks]) {
    final picked = _for(tasks);
    final ids = [for (final t in picked) t.id];
    if (!data.writable || ids.isEmpty) return;
    final back = picked.every((t) => t.archived);
    if (back) {
      _restore(ids);
      return;
    }
    data.write((store) => store.archiveTasks(ids));
    _after(tasks);
    showNotice(
      context,
      '${S.archive.t} · ${S.items.f({'n': ids.length})}',
      key: const Key('archived-snack'),
      action: (
        label: S.undoDrop.t,
        onPressed: () => _restore(ids),
        key: const Key('archived-undo'),
      ),
    );
  }

  void _restore(List<int> ids) {
    try {
      data.write((store) => store.restoreTasks(ids));
      data.selection.clear();
    } on StateError {
      showNotice(
        context,
        S.restoreBlocked.t,
        key: const Key('restore-blocked'),
      );
    }
  }

  /// Edits the picked bundle's names: its client, the work's title (all
  /// its episodes), the episode's number and subtitle, the part's label.
  Future<void> edit([List<TaskRow>? tasks]) async {
    final picked = _for(tasks);
    if (!data.writable || picked.isEmpty || !oneBundle(picked)) return;
    final t = picked.first;
    final episodes = await data.reader?.episodes(t.workId) ?? const [];
    if (!context.mounted) return;
    final clientId = data.works[t.workId]?.clientId;
    final e = await editBundle(
      context,
      initial: (
        clientId: clientId,
        workTitle: t.workTitle,
        episodeNumber: t.episodeNumber,
        episodeTitle: episodes
            .where((x) => x.id == t.episodeId)
            .firstOrNull
            ?.title,
        partLabel: t.partId == null ? null : t.partLabel,
      ),
      clientName: clientId == null ? null : data.clients[clientId]?.name,
      act: this,
    );
    if (e == null || !context.mounted) return;
    data.write((store) => applyBundleEdit(store, t, e));
    _after(tasks);
  }

  /// Adds cuts to unit [g] (its 「+」): numbers picked as on the register
  /// screen, then cuts with [g]'s stage task under its deadline.
  Future<void> addCuts(PartGroup g) async {
    final store = data.store;
    if (store == null) return;
    if (g.kind == GroupKind.items) return _addItems(g);
    final names = await askNewCuts(
      context,
      style: store.settings.cutStyle,
      taken: {for (final c in store.cuts(g.episodeId)) c.number},
      preview: (names) => unitAddPreview(store, g, names),
    );
    if (names == null || !context.mounted) return;
    var skipped = 0;
    data.write(
      (store) => skipped = addCutsToUnit(store, g, names).skipped.length,
    );
    if (skipped > 0 && context.mounted) {
      showNotice(
        context,
        S.skippedN.f({'n': skipped}),
        key: const Key('add-skipped'),
      );
    }
  }

  /// 「콘티 추가」 and the like on an item card: named lines, registered
  /// as the register screen does, under the card's dates.
  Future<void> _addItems(PartGroup g) async {
    final entries = await askNewItems(
      context,
      stage: g.stageName,
      title: S.addX.f({'x': stageText(g.stageName)}),
    );
    if (entries == null || !context.mounted) return;
    var skipped = 0;
    data.write(
      (s) => skipped = registerItems(
        s,
        ItemDraft(
          workId: g.workId,
          episodeId: g.episodeId,
          stage: g.stageName,
          items: entries,
          kickoffAt: g.kickoffAt,
          dueAt: g.dueAt,
        ),
      ).skipped.length,
    );
    if (skipped > 0 && context.mounted) {
      showNotice(
        context,
        S.skippedN.f({'n': skipped}),
        key: const Key('add-skipped'),
      );
    }
  }

  /// Joins the picked cuts as shared, or takes their group apart.
  void share([List<TaskRow>? tasks]) {
    final picked = _for(tasks);
    final a = shareActionFor(picked);
    if (a == null) return;
    data.write((s) => applyShare(s, picked, a));
    _after(tasks);
  }

  /// Renames the one picked cut; a number already in its episode is
  /// refused with a note.
  Future<void> renameCut([List<TaskRow>? tasks]) async {
    final picked = _for(tasks);
    final cuts = pickedCuts(picked);
    if (cuts.length != 1) return;
    final t = picked.firstWhere((t) => t.cutId == cuts.single);
    final style = data.store!.settings.cutStyle;
    // The value alone in the field (12, 12A); the notation outside it.
    final name = await askName(
      context,
      title: S.cutName.t,
      initial: parseCutInput(t.cutNumber ?? '', style),
      prefix: style.prefix,
    );
    if (name == null || name.trim().isEmpty || !context.mounted) return;
    try {
      data.write((s) => s.renumberCuts({cuts.single: name.trim()}));
      _after(tasks);
    } on StateError {
      showNotice(
        context,
        S.cutsTaken.f({'names': name.trim()}),
        key: const Key('rename-clash'),
      );
    }
  }

  /// Takes the picked cuts out (missing numbers: every stage of them) at
  /// once; the snack bar's undo puts them back.
  void takeOut([List<TaskRow>? tasks]) {
    final cuts = pickedCuts(_for(tasks));
    if (cuts.isEmpty) return;
    data.write((s) => s.removeCutIds(cuts));
    _after(tasks);
    showNotice(
      context,
      '${S.takeOut.t} · ${cuts.length} cut',
      key: const Key('takeout-snack'),
      action: (
        label: S.undoDrop.t,
        onPressed: () => data.write((s) => putBack(s, cuts)),
        key: const Key('takeout-undo'),
      ),
    );
  }

  /// Deletes the picked tasks for good, after a confirmation that says
  /// what goes with them (cuts, emptied episodes and titles, timer time).
  Future<void> delete([List<TaskRow>? tasks]) async {
    final reader = data.reader;
    final ids = [for (final t in _for(tasks)) t.id];
    if (!data.writable || reader == null || ids.isEmpty) return;
    final summary = await reader.deletionSummary(ids);
    if (!context.mounted) return;
    final ok = await confirmDelete(context, summary);
    if (ok != true || !context.mounted) return;
    data.write((store) => store.deleteTasks(ids));
    _after(tasks);
  }

  /// The picked cuts' own deadline: one date, a new round for each cut
  /// (their own deadline over the part's).
  Future<void> dueForPicked([List<TaskRow>? tasks]) async {
    final picked = _for(tasks);
    if (picked.isEmpty) return;
    final now = data.clock();
    final d = await pickDay(
      context,
      title: S.pickDue.t,
      value: picked.first.dueAt,
      today: now,
    );
    if (d == null || !context.mounted) return;
    final due = endOfDay(d);
    data.write((store) {
      for (final t in picked) {
        store.extendDue(DueTarget.task(t.id), due);
      }
    });
    _after(tasks);
  }

  /// The picked cuts' first hand-in, moved to one day; the ones not
  /// handed in are skipped (유저 2026-12-13).
  Future<void> handedInForPicked() async {
    final picked = [
      for (final t in data.picked)
        if (t.handedIn[1] != null) t,
    ];
    if (picked.isEmpty) return;
    final d = await pickDay(
      context,
      title: S.handedIn.t,
      value: picked.first.handedIn[1],
      today: data.clock(),
    );
    if (d == null || !context.mounted) return;
    data.write((store) {
      for (final t in picked) {
        store.setHandedInDay(t.id, d);
      }
    });
    data.selection.clear();
  }

  /// Fills an empty document with example work.
  void fill(void Function(CatalogueStore store, DateTime now) sample) =>
      data.write((s) => sample(s, data.clock()));

  // ---- names and registration --------------------------------------------

  int createClient(String name) => _made((s) => s.addClient(name));

  int createWork(String title, int? client, int? preset) =>
      _made((s) => s.createWork(title, clientId: client, presetId: preset));

  /// The store keeps the typed number's value (#07 → 7).
  int createEpisode(int work, String typed) =>
      _made((s) => s.addEpisode(work, typed));

  /// 「회사와 작품」.
  Future<void> openNames() => showNamesWindow(context, this);

  // ---- the document's settings -------------------------------------------

  void changeSettings(void Function(SettingsStore s) change) =>
      data.write((s) => change(s.settings));

  /// The stage lists a new work can take.
  StageSetWrites get presetWrites => StageSetWrites(
    create: (name) => data.write((s) => s.createPreset(name, const [])),
    rename: (id, name) => data.write((s) => s.renamePreset(id, name)),
    setStages: (id, stages) => data.write((s) => s.setPresetStages(id, stages)),
    delete: (id) => data.write((s) => s.deletePreset(id)),
    makeDefault: (id) => data.write((s) => s.setDefaultPreset(id)),
    onUndo: undo,
  );

  /// The roles: the stages the user takes on.
  StageSetWrites get roleWrites => StageSetWrites(
    create: (name) => data.write((s) => s.createRole(name, const [])),
    rename: (id, name) => data.write((s) => s.renameRole(id, name)),
    setStages: (id, stages) => data.write((s) => s.setRoleStages(id, stages)),
    delete: (id) => data.write((s) => s.deleteRole(id)),
    reorder: (ids) => data.write((s) => s.reorderRoles(ids)),
    onUndo: undo,
  );

  // What the lists of what is registered do to a line ([CatalogueLists]).

  void renameClient(int id, String name) =>
      data.write((s) => s.renameClient(id, name));

  void deleteClient(int id) => data.write((s) => s.deleteClient(id));

  void renameWork(int id, String title) =>
      data.write((s) => s.renameWork(id, title));

  void deleteWork(int id) => data.write((s) => s.deleteWork(id));

  void renameEpisode(int id, String number, {String? title}) =>
      data.write((s) => s.renameEpisode(id, number, title: title));

  void deleteEpisode(int id) => data.write((s) => s.deleteEpisode(id));

  void renamePart(int id, String label) =>
      data.write((s) => s.renamePart(id, label));

  void deletePart(int id) => data.write((s) => s.deletePart(id));

  /// The work counts its cuts by scene, or not.
  void setUsesScenes(int work, bool on) =>
      data.write((s) => s.setWorkUsesScenes(work, on));

  /// A work's own stage list, in its window over [over]; [after] each
  /// change.
  Future<void> editStages(
    BuildContext over,
    int work, {
    VoidCallback? after,
  }) async {
    final reader = data.reader;
    if (!data.writable || reader == null) return;
    await showWorkStages(
      over,
      workId: work,
      title: S.workStages.t,
      reader: reader,
      write: (body) {
        data.write(body);
        after?.call();
      },
    );
  }

  void setClientColor(int id, int argb) =>
      data.write((s) => s.setClientColor(id, argb));

  void setWorkColor(int id, int? argb) =>
      data.write((s) => s.setWorkColor(id, argb));

  /// The register screen's form: one write, one undo step.
  Registered registerAll(List<RegistrationDraft> cuts, List<ItemDraft> items) {
    var done = (tasks: <int>[], skipped: <String>[]);
    data.write((s) => done = registerForm(s, cuts, items));
    return done;
  }

  /// What registering [cuts] would do, for the form's cells.
  Map<String, CellPlan> preview(
    int episode,
    CutDraft cuts,
    List<String> stages,
  ) => registrationPreview(
    data.store!,
    episodeId: episode,
    cuts: cuts,
    stages: stages,
  );

  /// Writes with [make] and hands back the new row's id.
  int _made(int Function(CatalogueStore store) make) {
    var id = 0;
    data.write((s) => id = make(s));
    return id;
  }

  // ---- what the views draw cards with --------------------------------------

  UnitWiring wiring() => UnitWiring(
    signals: data.signals,
    paces: data.paces,
    selection: data.selection,
    clientOf: clientOf,
    onDue: when(setDue),
  );

  /// Every client as a tag, by id.
  Map<int, ClientTag> get clientTags => {
    for (final e in data.clients.entries) e.key: clientTag(e.value),
  };

  /// A card's client (its work's), as a tag.
  ClientTag? clientOf(PartGroup g) => switch (data.clientOf(g)) {
    final c? => clientTag(c),
    null => null,
  };
}
