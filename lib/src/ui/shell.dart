import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide UndoHistory;
import 'package:flutter/services.dart';

import '../controllers/registration.dart';
import '../controllers/selection.dart';
import '../controllers/unit_actions.dart';
import '../controllers/view_filter.dart';
import '../core/clock.dart';
import '../core/size_class.dart';
import '../models/dashboard.dart';
import '../models/lanes.dart';
import '../models/number_style.dart';
import '../models/progress.dart';
import '../models/catalogue.dart';
import '../services/catalogue_reader.dart';
import '../services/catalogue_store.dart';
import '../services/device_settings.dart';
import '../services/document_session.dart';
import '../services/undo_history.dart';
import '../services/work_timer.dart';
import 'add_cuts.dart';
import 'bundle_editor.dart';
import 'catalogue_browser.dart';
import 'client_chip.dart';
import 'delete_confirm.dart';
import 'document_menu.dart';
import 'empty_start.dart';
import 'event_editor.dart';
import 'filter.dart';
import 'format.dart';
import 'other_devices.dart';
import 'hold.dart';
import 'item_lines.dart';
import 'due_button.dart';
import 'palette.dart';
import 'part_line.dart';
import 'pick_field.dart';
import 'time_editor.dart';
import 'selection_bar.dart';
import 'theme.dart';
import 'timer_bar.dart';
import 'undo.dart';
import 'widgets.dart';
import 'views/chart.dart';
import 'views/dashboard_view.dart';
import 'views/register_view.dart';
import 'views/settings_view.dart';
import 'views/sheet_view.dart';
import 'views/stats_view.dart';
import 'views/work_time_card.dart';
import 'views/timeline_view.dart';
import 'views/work_view.dart';
import 'text/strings.dart';
import 'fit_text.dart';
import 'notice.dart';

/// The app's views: the list, the production timeline, the user's own
/// work on parallel lanes, registration and settings.
enum AppView {
  // First on the bar, as an icon (유저 2026-11-28).
  dashboard(S.viewDashboard, Icons.dashboard_outlined),
  list(S.viewList),
  timeline(S.tabSchedule),
  work(S.tabPlan),
  register(S.viewRegister),
  stats(S.viewStats),
  settings(S.viewSettings);

  const AppView(this.word, [this.icon]);

  final S word;

  /// Shown in place of the word on the bar (the word is its tooltip).
  final IconData? icon;

  String get label => word.t;
}

/// App frame: a top bar, the current view, and the view switcher along
/// the bottom — the same on every screen.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    this.initialView = AppView.list,
    this.reader,
    this.store,
    this.timer,
    this.clock = systemClock,
    this.session,
    this.picker = const PlatformPicker(),
    this.remote,
    this.deviceId,
    this.onSample,
  });

  /// Fills an empty document with example work (the web preview's first
  /// run); null offers only 등록.
  final void Function(CatalogueStore store, DateTime now)? onSample;

  final AppView initialView;

  /// Reads the user's catalogue off the main isolate; null shows empty
  /// views.
  final CatalogueReader? reader;

  /// Writes on the main isolate (status changes); null keeps the app
  /// read-only.
  final CatalogueStore? store;

  /// The work timer's store (writes on the main isolate).
  final WorkTimerStore? timer;

  /// Source of "now" for deadlines; injectable for tests.
  final Clock clock;

  /// The document this app edits (autosave, open, save as); null hides
  /// the file menu.
  final DocumentSessionBase? session;
  final DocumentPicker picker;

  /// The last resume check, for the save-state icon.
  final ValueListenable<RemoteCheck?>? remote;

  /// This device's id in the document's devices list: the others are
  /// shown beside the document's name ([OtherDevices]); null: none.
  final String? deviceId;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late AppView _view = widget.initialView;
  List<PartGroup> _groups = const [];

  /// Rest weekdays, days off and holidays, for the charts' backgrounds.
  ChartDays _days = const ChartDays();

  /// Dated events by episode, for the timeline.
  Map<int?, List<EventRow>> _events = const {};

  /// Events of one card, by its key (a long press on its bar).
  Map<String, List<EventRow>> _cardEvents = const {};

  /// The first read has come back (an empty document is then truly empty).
  bool _loaded = false;

  /// The last board read and the document's stamp then ([_loadGroups]).
  ScheduleBoard? _board;
  int? _revision;
  Map<String, GroupSignals> _signals = const {};
  Map<String, StagePace> _paces = const {};
  LaneLayout? _lanes;
  ViewFilter _filter = const ViewFilter();
  Map<int, ({String title, int? clientId})> _works = const {};
  Map<int, ClientTag> _clients = const {};
  List<RoleRow> _roles = const [];
  final _selection = TaskSelection();
  int _refresh = 0;

  StreamSubscription<DocumentChange>? _doc;

  @override
  void dispose() {
    _reveal.dispose();
    unawaited(_doc?.cancel());
    widget.remote?.removeListener(_onRemote);
    _selection.dispose();
    super.dispose();
  }

  void _onDocument(DocumentChange change) {
    if (!mounted) return;
    switch (change) {
      case DocumentChange.content:
        _reloadAll();
      case DocumentChange.merged:
        // Another device's changes are in (유저 2026-12-02): one short
        // line; a newer one takes its place (showNotice), never a pile.
        showNotice(
          context,
          S.docMerged.t,
          key: const Key('doc-merged'),
          icon: Icons.sync,
        );
      case DocumentChange.state:
        setState(() {});
    }
  }

  /// Moves every picked task to [status], then reloads the views.
  void _apply(TaskStatus status) {
    final store = widget.store;
    if (store == null || _selection.isEmpty) return;
    store.setStatusMany(_selection.ids, status);
    _selection.clear();
    _reloadAll();
  }

  @override
  void initState() {
    super.initState();
    _timerTask = widget.timer?.running()?.taskId;
    if (_timerTask == null) unawaited(_restoreTimerTarget());
    if (widget.store case final s?) {
      episodeStyle.value = s.settings.episodeStyle;
    }
    _doc = widget.session?.changes.listen(_onDocument);
    widget.remote?.addListener(_onRemote);
    unawaited(_loadGroups());
  }

  /// The file came back to life from this device's last save: say so.
  void _onRemote() {
    if (!mounted || widget.remote?.value is! RemoteRepaired) return;
    showNotice(
      context,
      S.docRepaired.t,
      key: const Key('doc-repaired'),
      icon: Icons.settings_backup_restore,
    );
  }

  /// Reloads the sheet's groups; the last ones stay on screen meanwhile.
  Future<void> _loadGroups() async {
    final reader = widget.reader;
    if (reader == null) return;
    final done = _filter.showDone;
    final today = widget.clock();
    // Events of one card (its bar), by card key: loaded alongside.
    final cardsLoading = reader.cardEvents(
      from: today.subtract(const Duration(days: 120)),
      to: today.add(const Duration(days: 240)),
    );
    // The cards, signals, lanes and paces in one read ([ScheduleBoard]);
    // the reader hands back the same answer while nothing was written.
    final (board, works, clients, roles, events, holidays, rest) = await (
      reader.board(
        // Archived work is often handed in: listed then too.
        includeDone: done || _filter.showArchived,
        includeHandedOff: _filter.showHandedOff,
        includeArchived: _filter.showArchived,
      ),
      reader.works(),
      reader.clients(),
      reader.roles(),
      // Events a few months either side (the chart scrolls).
      reader.events(
        from: today.subtract(const Duration(days: 120)),
        to: today.add(const Duration(days: 240)),
      ),
      reader.holidays(
        from: today.subtract(const Duration(days: 120)),
        to: today.add(const Duration(days: 240)),
      ),
      reader.restDays(),
    ).wait;
    final cards = await cardsLoading;
    if (!mounted) return;
    // Nothing written since the last load: the screen already shows it.
    final revision = widget.store?.revision;
    if (_loaded &&
        identical(board, _board) &&
        revision != null &&
        revision == _revision) {
      _stale = false;
      return;
    }
    _board = board;
    _revision = revision;
    setState(() {
      if (_stale) _refresh++;
      _stale = false;
      _loaded = true;
      _events = events;
      _cardEvents = cards;
      final st = widget.store;
      _days = ChartDays(
        restWeekdays:
            st?.settings.restWeekdays ??
            const {DateTime.saturday, DateTime.sunday},
        daysOff: [for (final d in rest) DaysOff(d.date)],
        holidays: st == null || st.settings.showHolidays
            ? {for (final h in holidays) h.date: h.name}
            : const {},
        events: events[null] ?? const [],
      );
      _works = {
        for (final w in works) w.id: (title: w.title, clientId: w.clientId),
      };
      _clients = {
        for (final c in clients)
          c.id: (name: c.name, color: clientColorOf(c.id, c.color)),
      };
      _roles = roles;
      _groups = board.groups;
      _signals = board.signals;
      _paces = {for (final p in board.paces) p.stageName: p};
      _lanes = board.layout;
      // The time bar's cut may have changed too: asked again.
      _timerRowFor = null;
    });
  }

  /// A new event on [g]'s episode, on [day] (a long press on the
  /// timeline).
  Future<void> _newEvent(PartGroup g, DateTime day) async {
    final a = await showEventEditor(context, day: day);
    if (a is! EventSave) return;
    // On that card alone (its bar), not the whole episode.
    _write(
      (s) => s.addEvent(
        card: g.key,
        date: day,
        timeMinutes: a.timeMinutes,
        title: a.title,
        note: a.note,
      ),
    );
  }

  /// A new event of no episode on [day] (a tap on the date
  /// ruler): a day off, or a dated note.
  Future<void> _newRulerEvent(DateTime day) async {
    final a = await showEventEditor(context, day: day, global: true);
    if (a is! EventSave) return;
    _write(
      (s) => s.addEvent(
        date: day,
        timeMinutes: a.timeMinutes,
        title: a.title,
        note: a.note,
        rest: a.rest,
      ),
    );
  }

  /// An event tapped: the same window edits or removes it.
  Future<void> _editEvent(EventRow e) async {
    final a = await showEventEditor(
      context,
      day: e.date,
      existing: e,
      global: e.episodeId == null,
    );
    switch (a) {
      case EventSave():
        _write(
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
        _write((s) => s.deleteEvent(e.id));
      case null:
    }
  }

  /// A unit's client: its work's, with the client's colour.
  ClientTag? _clientOf(PartGroup g) {
    final id = _works[g.workId]?.clientId;
    return id == null ? null : _clients[id];
  }

  /// The cut last put on the time bar, back on it (paused).
  Future<void> _restoreTimerTarget() async {
    final id = await widget.reader?.timerTarget();
    if (id != null && mounted && _timerTask == null) {
      setState(() => _timerTask = id);
    }
  }

  /// The task the timer last ran on, for resume.
  int? _timerTask;

  /// The time bar's cut when the sheet hides it, and the id it was last
  /// asked for ([_timerTarget]).
  TaskRow? _timerRow;
  int? _timerRowFor;

  Future<void> _readTimerRow(int id) async {
    final rows = await widget.reader?.taskRows(includeDone: true);
    final row = rows?.where((t) => t.id == id).firstOrNull;
    if (mounted && _timerRowFor == id && row != null) {
      setState(() => _timerRow = row);
    }
  }

  /// The cut on the time bar and its unit — from the sheet, or (when the
  /// sheet hides it, e.g. just submitted) from the document, read off
  /// the main isolate: the bar keeps its cut (the last one read, until
  /// the answer comes).
  (TaskRow, PartGroup)? _timerTarget(int? id) {
    if (id == null) return null;
    for (final g in _groups) {
      for (final t in g.tasks) {
        if (t.id == id) return (t, g);
      }
    }
    if (_timerRowFor != id) {
      _timerRowFor = id;
      unawaited(_readTimerRow(id));
    }
    final row = _timerRow;
    return row == null || row.id != id ? null : (row, PartGroup([row]));
  }

  Widget _timerBar() {
    final timer = widget.timer;
    final running = timer?.running();
    final id = running?.taskId ?? _timerTask;
    final target = _timerTarget(id);
    final on = running != null && running.taskId == id;
    final writable = widget.store != null;
    return TimerBar(
      running: on,
      task: target?.$1,
      group: target?.$2,
      clock: widget.clock,
      worked: timer == null || id == null ? null : () => timer.workedOn(id),
      onToggle: timer == null || id == null
          ? null
          : () {
              timer.toggle(taskId: id);
              setState(() => _timerTask = id);
            },
      onPickCut: timer == null ? null : () => _pickTimerCut(target?.$1),
      onPickWork: target == null
          ? null
          : () => _browseForTimer(browsePathTo(target.$2, BrowseLevel.work)),
      onPickEpisode: target == null
          ? null
          : () => _browseForTimer(browsePathTo(target.$2, BrowseLevel.episode)),
      onPickStage: target == null
          ? null
          : () => _pickTimerStage(target.$1, target.$2),
      onStatus: !writable || id == null
          ? null
          : (st) => _write((store) => store.setStatus(id, st)),
      onEditTime: timer == null || target == null || widget.reader == null
          ? null
          : () => unawaited(
              showTimeEditor(
                context,
                title: taskLabel(target.$1),
                now: widget.clock(),
                edits: TimeEdits(
                  load: () => widget.reader!.intervalsOf(target.$1.id),
                  edit: (i, {start, stop}) {
                    timer.editInterval(i, start: start, stop: stop);
                    setState(() => _refresh++);
                  },
                  add: (a, b) {
                    timer.addInterval(taskId: target.$1.id, start: a, stop: b);
                    setState(() => _refresh++);
                  },
                  delete: (i) {
                    timer.deleteInterval(i);
                    setState(() => _refresh++);
                  },
                ),
              ),
            ),
    );
  }

  /// The time bar's cut: the others of its unit (same work, episode,
  /// part and stage), in cut order, the current one in the middle; with
  /// none on the bar yet, the catalogue to walk down.
  Future<void> _pickTimerCut(TaskRow? now) async {
    final reader = widget.reader;
    if (reader == null) return;
    if (now == null) return _browseForTimer(null);
    final rows = sortedByCutNumber(
      [
        now,
        for (final t in await reader.tasksBeside(now.id))
          if (t.groupKey == now.groupKey) t,
      ]..sort((a, b) => (a.cutId ?? 0).compareTo(b.cutId ?? 0)),
      taskLabel,
      widget.store?.settings.cutStyle,
    );
    if (!mounted) return;
    // A shared group is one cut here too: its first task, its numbers.
    final units = cutUnits(rows);
    final current = units.firstWhere((u) => u.any((t) => t.id == now.id));
    final picked = await showCenteredPicker<int>(
      context: context,
      title: S.cutName.t,
      current: current.first.id,
      searchable: units.length > 12,
      search: (q) async => [
        for (final u in units)
          if (q.isEmpty || unitText(u).contains(q))
            (value: u.first.id, title: unitText(u), note: null),
      ],
    );
    if (picked != null) _pickForTimer(picked.value);
  }

  /// The catalogue as a page to walk down (from [start], or the top) to a
  /// cut for the time bar.
  Future<void> _browseForTimer(BrowsePath? start) async {
    final pick = await browseCatalogue(
      context,
      groups: _groups,
      clientOf: _clientOf,
      start: start,
      cutStyle: widget.store?.settings.cutStyle,
    );
    final cut = pick?.cut;
    if (cut != null) _pickForTimer(cut.first.id);
  }

  /// Another stage of the same cuts (the same part of the same episode):
  /// the bar moves to the same cut there, else that unit's first.
  Future<void> _pickTimerStage(TaskRow now, PartGroup g) async {
    final stages = [
      for (final o in _groups)
        if (o.workId == g.workId &&
            o.episodeId == g.episodeId &&
            o.kind == g.kind &&
            o.partId == g.partId)
          o,
    ]..sort((a, b) => a.stagePosition.compareTo(b.stagePosition));
    if (stages.length < 2) return;
    final picked = await showCenteredPicker<String>(
      context: context,
      title: S.stage.t,
      current: g.key,
      searchable: false,
      search: (q) async => [
        for (final o in stages)
          (value: o.key, title: stageText(o.stageName), note: null),
      ],
    );
    if (picked == null || picked.value == g.key) return;
    final to = stages.firstWhere((o) => o.key == picked.value);
    final same = to.tasks.where((t) => t.cutId == now.cutId).firstOrNull;
    final first = same ?? to.tasks.firstOrNull;
    if (first != null) _pickForTimer(first.id);
  }

  /// Puts a cut on the time bar. Recording starts only when the user
  /// chose that in settings; otherwise the bar waits, paused.
  void _pickForTimer(int taskId) {
    final timer = widget.timer;
    if (timer == null) return;
    timer.selectionChanged(
      taskId,
      autoStart: widget.store?.settings.timerAutoStart ?? false,
    );
    // Remembered for the next start (not started then, by itself).
    widget.store?.setTimerTarget(taskId);
    setState(() => _timerTask = taskId);
  }

  /// Runs one write on the store, then reloads every view.
  void _write(void Function(CatalogueStore store) body, {bool drawn = false}) {
    final store = widget.store;
    if (store == null) return;
    // All or nothing, and one undo step.
    store.batch(() => body(store));
    _reloadAll(drawn: drawn);
  }

  /// Every view reads the document again.
  ///
  /// The screen is built again once, when the document answers — and
  /// once more right now only when something was [drawn] ahead of the
  /// answer (a row's new place, a setting's switch).
  void _reloadAll({bool drawn = false}) {
    final store = widget.store;
    if (store != null) episodeStyle.value = store.settings.episodeStyle;
    if (widget.reader == null) {
      setState(() => _refresh++);
      return;
    }
    _stale = true;
    if (drawn) setState(() {});
    unawaited(_loadGroups());
  }

  /// A write is waiting for its answer: the views that read for
  /// themselves ([_refresh]) read again when it comes.
  bool _stale = false;

  /// The document's undo history (every write is a step), if recorded.
  UndoHistory? get _history =>
      widget.store == null ? null : UndoHistory.of(widget.store!.db);

  /// Takes back the last write (the keys and ↶), then reloads the views.
  /// The file menu's keys ([DocumentMenu]): new, open, save, save as.
  /// In a browser 저장 is the export, as the menu says.
  Map<String, VoidCallback>? _fileKeys(BuildContext context) {
    final session = widget.session;
    if (session == null) return null;
    final menu = DocumentMenu(session: session, picker: widget.picker);
    void run(Future<void> Function(BuildContext) job) =>
        unawaited(job(context));
    return {
      ShortcutAction.fileNew: () => run(menu.newDocument),
      ShortcutAction.fileOpen: () => run(menu.open),
      ShortcutAction.fileSave: () =>
          run(menu.browser ? menu.saveAs : menu.saveNow),
      ShortcutAction.fileSaveAs: () => run(menu.saveAs),
    };
  }

  void _undo() {
    if (_history?.undo() ?? false) _reloadAll();
  }

  void _redo() {
    if (_history?.redo() ?? false) _reloadAll();
  }

  void _setFilter(ViewFilter f) {
    final reload =
        f.showDone != _filter.showDone ||
        f.showHandedOff != _filter.showHandedOff ||
        f.showArchived != _filter.showArchived;
    setState(() => _filter = f);
    if (reload) unawaited(_loadGroups());
  }

  /// Units passing the filter, in the stored order.
  List<PartGroup> _visible(DateTime now) {
    final clientOf = {for (final e in _works.entries) e.key: e.value.clientId};
    return [
      for (final g in _groups)
        if (_filter.matches(g, now, clientOf)) g,
    ];
  }

  /// A drag in the list: [shownKeys] in their new order. Hidden units
  /// keep their slots. The rows are drawn in the new order at once — the
  /// document's answer, the same order, then moves nothing (no row
  /// drops back to where it was while the write is read again).
  void _reorder(List<String> shownKeys) {
    final shown = shownKeys.toSet();
    final next = shownKeys.iterator;
    final order = [
      for (final g in _groups)
        if (shown.contains(g.key)) (next..moveNext()).current else g.key,
    ];
    final byKey = {for (final g in _groups) g.key: g};
    _groups = [for (final k in order) ?byKey[k]];
    _write((store) => store.setGroupOrder(order), drawn: true);
  }

  /// A card's bar dropped on [lane] of the work chart: drawn at once
  /// where the document will put it (the overflow rows, if it overlaps
  /// a bar of that lane), as [_reorder] does.
  void _pinLane(String key, int lane) {
    if (_lanes case final l? when l.laneOf.containsKey(key)) {
      _lanes = lanesWithPin(l, key, lane);
    }
    _write((s) => s.pinLane(key, lane), drawn: true);
  }

  /// The shared filter: the list, both charts and the statistics.
  Widget _filterButton() => FilterButton(
    filter: _filter,
    onChanged: _setFilter,
    clients: _clients,
    works: {
      for (final w in _works.entries)
        if (_groups.any((g) => g.workId == w.key)) w.key: w.value.title,
    },
  );

  List<Widget> _toolbar() => [
    ToolbarButton(
      key: const Key('sort-by-due'),
      label: S.sortByDue.t,
      icon: Icons.sort,
      selected: false,
      onTap: widget.store == null
          ? null
          : () => _write((s) => s.clearGroupOrder()),
    ),
    _filterButton(),
  ];

  static DateTime _startOf(DateTime d) => DateTime(d.year, d.month, d.day);
  static DateTime _endOf(DateTime d) =>
      DateTime(d.year, d.month, d.day, 23, 59);

  /// A timeline bar dropped: the unit's production kickoff and deadline.
  void _schedule(PartGroup g, DateTime kickoff, DateTime due) =>
      _write((store) {
        final k = _startOf(kickoff);
        final d = _endOf(due);
        if (g.kind == GroupKind.part) {
          store.setPartSchedule(g.partId!, g.stageId, kickoffAt: k, dueAt: d);
        } else {
          for (final t in g.tasks) {
            store.setTaskKickoff(t.id, k);
            store.setTaskDue(t.id, d);
          }
        }
      });

  /// A deadline picked (D label, details or timeline): a new round — the
  /// deadline was extended (2차 …), or the 1st when there was none.
  void _setDue(PartGroup g, DateTime due) => _write((store) {
    for (final target in dueTargets(g)) {
      store.extendDue(target, due);
    }
  });

  /// The rounds of a unit's deadline (one target: a part or storyboard).
  Future<List<DueRevision>> _revisions(PartGroup g) async {
    final reader = widget.reader;
    final targets = dueTargets(g);
    if (reader == null || targets.length != 1) return const [];
    return reader.dueRevisions(targets.single);
  }

  /// Corrects one round of a unit's deadline.
  void _editRevision(PartGroup g, int revision, DateTime due) =>
      _write((store) {
        for (final target in dueTargets(g)) {
          store.editDueRevision(target, revision, due);
        }
      });

  /// Puts [tasks] on hold, asking why and until when — or, when every open
  /// one already waits, takes them off. Whole parts are held as parts, so
  /// cuts added later follow.
  Future<void> _toggleHold(List<TaskRow> tasks) async {
    final plan = HoldPlan.of(_groups, tasks);
    if (widget.store == null || plan.isEmpty) return;
    final note = plan.release ? null : await askHold(context);
    if (!plan.release && note == null) return;
    _write(
      (store) => plan.apply(store, reason: note?.reason, until: note?.until),
    );
    _selection.clear();
  }

  /// Takes the picked tasks off the user (work moved to someone else) at
  /// once, with an undo; picked tasks already pulled come back instead.
  void _handOff() {
    final (:back, :ids) = planHandOff(_pickedTasks);
    if (widget.store == null || ids.isEmpty) return;
    _write((store) => back ? store.undoHandOff(ids) : store.handOff(ids));
    _selection.clear();
    if (back) return;
    showNotice(
      context,
      '${S.dropped.t} · ${S.items.f({'n': ids.length})}',
      key: const Key('dropped-snack'),
      action: (
        label: S.undoDrop.t,
        onPressed: () => _write((store) => store.undoHandOff(ids)),
        key: const Key('dropped-undo'),
      ),
    );
  }

  /// Puts the picked tasks away (보관) at once, with an undo; when every
  /// one is already put away (shown by the filter), brings them back —
  /// or says why not, when the same cut × stage is in work again.
  void _archive() {
    final picked = _pickedTasks;
    final ids = [for (final t in picked) t.id];
    if (widget.store == null || ids.isEmpty) return;
    final back = picked.every((t) => t.archived);
    if (back) {
      _restore(ids);
      return;
    }
    _write((store) => store.archiveTasks(ids));
    _selection.clear();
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
      _write((store) => store.restoreTasks(ids));
      _selection.clear();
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
  Future<void> _edit() async {
    final picked = _pickedTasks;
    if (widget.store == null || picked.isEmpty || !oneBundle(picked)) return;
    final t = picked.first;
    final episodes = await widget.reader?.episodes(t.workId) ?? const [];
    if (!mounted) return;
    final clientId = _works[t.workId]?.clientId;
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
      clientName: clientId == null ? null : _clients[clientId]?.name,
      reader: widget.reader,
      onCreateClient: (name) {
        var id = 0;
        _write((s) => id = s.addClient(name));
        return id;
      },
      onClientColor: (id, argb) => _write((s) => s.setClientColor(id, argb)),
    );
    if (e == null || !mounted) return;
    _write((store) => applyBundleEdit(store, t, e));
    _selection.clear();
  }

  /// Adds cuts to unit [g] (its 「+」): numbers picked as on the register
  /// screen, then cuts with [g]'s stage task under its deadline.
  Future<void> _addCuts(PartGroup g) async {
    final store = widget.store;
    if (store == null) return;
    if (g.kind == GroupKind.items) return _addItems(g);
    final names = await askNewCuts(
      context,
      style: store.settings.cutStyle,
      taken: {for (final c in store.cuts(g.episodeId)) c.number},
      preview: (names) => unitAddPreview(store, g, names),
    );
    if (names == null || !mounted) return;
    var skipped = 0;
    _write((store) => skipped = addCutsToUnit(store, g, names).skipped.length);
    if (skipped > 0 && mounted) {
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
    if (entries == null || !mounted) return;
    var skipped = 0;
    _write(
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
    if (skipped > 0 && mounted) {
      showNotice(
        context,
        S.skippedN.f({'n': skipped}),
        key: const Key('add-skipped'),
      );
    }
  }

  /// Joins the picked cuts as shared, or takes their group apart.
  void _share() {
    final picked = _pickedTasks;
    final a = shareActionFor(picked);
    if (a == null) return;
    _write((s) => applyShare(s, picked, a));
    _selection.clear();
  }

  /// Renames the one picked cut; a number already in its episode is
  /// refused with a note.
  Future<void> _renameCut() async {
    final picked = _pickedTasks;
    final cuts = pickedCuts(picked);
    if (cuts.length != 1) return;
    final t = picked.firstWhere((t) => t.cutId == cuts.single);
    final style = widget.store!.settings.cutStyle;
    // The value alone in the field (12, 12A); the notation outside it.
    final name = await askName(
      context,
      title: S.cutName.t,
      initial: parseCutInput(t.cutNumber ?? '', style),
      prefix: style.prefix,
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    try {
      _write((s) => s.renumberCuts({cuts.single: name.trim()}));
      _selection.clear();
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
  void _takeOut() {
    final cuts = pickedCuts(_pickedTasks);
    if (cuts.isEmpty) return;
    _write((s) => s.removeCutIds(cuts));
    _selection.clear();
    showNotice(
      context,
      '${S.takeOut.t} · ${cuts.length} cut',
      key: const Key('takeout-snack'),
      action: (
        label: S.undoDrop.t,
        onPressed: () => _write((s) => putBack(s, cuts)),
        key: const Key('takeout-undo'),
      ),
    );
  }

  /// Deletes the picked tasks for good, after a confirmation that says
  /// what goes with them (cuts, emptied episodes and titles, timer time).
  Future<void> _delete() async {
    final reader = widget.reader;
    final ids = [for (final t in _pickedTasks) t.id];
    if (widget.store == null || reader == null || ids.isEmpty) return;
    final summary = await reader.deletionSummary(ids);
    if (!mounted) return;
    final ok = await confirmDelete(context, summary);
    if (ok != true || !mounted) return;
    _write((store) => store.deleteTasks(ids));
    _selection.clear();
  }

  /// The picked cuts' own deadline: one date, a new round for each cut
  /// (their own deadline over the part's).
  Future<void> _dueForPicked() async {
    final picked = _pickedTasks;
    if (picked.isEmpty) return;
    final now = widget.clock();
    final d = await pickDay(
      context,
      title: S.pickDue.t,
      value: picked.first.dueAt,
      today: now,
    );
    if (d == null || !mounted) return;
    final due = DateTime(d.year, d.month, d.day, 23, 59);
    _write((store) {
      for (final t in picked) {
        store.extendDue(DueTarget.task(t.id), due);
      }
    });
    _selection.clear();
  }

  /// The picked cuts' first hand-in, moved to one day; the ones not
  /// handed in are skipped (유저 2026-12-13).
  Future<void> _handedInForPicked() async {
    final picked = [
      for (final t in _pickedTasks)
        if (t.handedIn[1] != null) t,
    ];
    if (picked.isEmpty) return;
    final d = await pickDay(
      context,
      title: S.handedIn.t,
      value: picked.first.handedIn[1],
      today: widget.clock(),
    );
    if (d == null || !mounted) return;
    _write((store) {
      for (final t in picked) {
        store.setHandedInDay(t.id, d);
      }
    });
    _selection.clear();
  }

  /// The picked tasks, for the selection bar's hold button.
  List<TaskRow> get _pickedTasks {
    final ids = _selection.ids;
    return [
      for (final g in _groups)
        for (final t in g.tasks)
          if (ids.contains(t.id)) t,
    ];
  }

  /// The production start (착수) picked in the details.
  void _setKickoff(PartGroup g, DateTime kickoff) => _write((store) {
    final k = _startOf(kickoff);
    if (g.kind == GroupKind.part) {
      store.setPartKickoff(g.partId!, g.stageId, k);
    } else {
      for (final t in g.tasks) {
        store.setTaskKickoff(t.id, k);
      }
    }
  });

  /// A work bar's end dragged: the user's own start and end.
  /// A stretch of [g]'s estimate, [start] to [end] (whole days), in
  /// [lane] when given.
  void _addSpan(PartGroup g, DateTime start, DateTime end, {int? lane}) =>
      _write((store) {
        final a = _startOf(start);
        store.addPlanSpan(
          g.key,
          a,
          _endOf(end.isBefore(a) ? start : end),
          lane: lane,
        );
      });

  void _updateSpan(int id, DateTime start, DateTime end) {
    _drawDates('span:$id', start, end);
    _write((store) {
      final a = _startOf(start);
      store.updatePlanSpan(id, a, _endOf(end.isBefore(a) ? start : end));
    }, drawn: true);
  }

  /// The work chart's bar [key] drawn on its new dates ahead of the
  /// document's answer — on the overflow rows if it now overlaps a bar
  /// of its lane, as the document will have it.
  void _drawDates(String key, DateTime start, DateTime end) {
    if (_lanes case final l? when l.laneOf.containsKey(key)) {
      _lanes = lanesWithDates(l, key, start, end.isBefore(start) ? start : end);
    }
  }

  /// A bar with no stretch (a card the estimate has not reached: its
  /// production dates stand in) given dates: the card's one stretch.
  void _plan(PartGroup g, DateTime start, DateTime end) {
    _drawDates(g.key, start, end);
    _write((store) {
      final a = _startOf(start);
      // An end picked before the start ends on the start day.
      final b = _endOf(end.isBefore(a) ? start : end);
      if (g.kind == GroupKind.part) {
        store.setPartPlan(g.partId!, g.stageId, start: a, end: b);
      } else {
        for (final t in g.tasks) {
          store.setTaskPlan(t.id, start: a, end: b);
        }
      }
    }, drawn: true);
  }

  void _select(AppView v) {
    if (v != _view) setState(() => _view = v);
  }

  /// A unit for the list to open and bring into sight.
  final _reveal = ValueNotifier<String?>(null);

  /// The dashboard's 「go to the card」: the list, that card open.
  void _openCard(PartGroup g) {
    _select(AppView.list);
    _reveal.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal.value = g.key);
  }

  Widget _viewFor(AppView v, ScreenLayout layout) {
    const plans = {
      AppView.dashboard,
      AppView.list,
      AppView.timeline,
      AppView.work,
    };
    if (_loaded && _works.isEmpty && plans.contains(v)) {
      final sample = widget.onSample;
      final store = widget.store;
      return EmptyStart(
        onRegister: () => _select(AppView.register),
        onSample: sample == null || store == null
            ? null
            : () => _write((s) => sample(s, widget.clock())),
      );
    }
    final now = widget.clock();
    final writable = widget.store != null;
    final shown = _visible(now);
    final toolbar = _toolbar();
    // One wiring for every view that opens a unit's details.
    final wiring = UnitWiring(
      signals: _signals,
      paces: _paces,
      selection: _selection,
      clientOf: _clientOf,
      onDue: writable ? _setDue : null,
      onHold: writable ? (g) => unawaited(_toggleHold(g.tasks)) : null,
      onKickoff: writable ? _setKickoff : null,
      onSpan: writable ? _updateSpan : null,
      onAddSpan: writable ? _addSpan : null,
      onRemoveSpan: writable
          ? (id) => _write((s) => s.deletePlanSpan(id))
          : null,
      revisionsOf: widget.reader == null ? null : _revisions,
      onEditRevision: writable ? _editRevision : null,
      onAddCuts: writable ? (g) => unawaited(_addCuts(g)) : null,
      onHandedIn: writable
          ? (t, take, d) => _write((s) => s.setHandedInDay(t.id, d, take: take))
          : null,
      onTaskTap: widget.timer == null
          ? null
          // A shared group's chip runs the timer on its first cut, and
          // is picked whole.
          : (u) => _selection.isEmpty
                ? _pickForTimer(u.first.id)
                : _selection.toggleUnit(u),
    );
    return switch (v) {
      AppView.dashboard => DashboardView(
        now: now,
        layout: layout,
        reader: widget.reader,
        visible: _view == AppView.dashboard,
        refresh: _refresh,
        clientOf: _clientOf,
        onOpen: _openCard,
        onWorked: () {
          workTimeDay.value = now;
          _select(AppView.stats);
        },
      ),
      AppView.list => SheetView(
        parts: shown,
        now: now,
        layout: layout,
        showDone: _filter.showDone,
        wiring: wiring,
        toolbar: toolbar,
        onReorder: writable ? _reorder : null,
        reveal: _reveal,
      ),
      AppView.timeline => TimelineView(
        parts: shown,
        toolbar: toolbar,
        onReorder: writable ? _reorder : null,
        onDue: writable ? _setDue : null,
        now: now,
        layout: layout,
        days: _days,
        selection: _selection,
        onSchedule: writable ? _schedule : null,
        details: (g) => wiring.details(g, client: true),
        events: _events,
        cardEvents: _cardEvents,
        onNewEvent: writable ? _newEvent : null,
        onEvent: writable ? _editEvent : null,
        onRulerPress: writable ? _newRulerEvent : null,
      ),
      AppView.work => WorkView(
        lanes: _lanes,
        wiring: wiring,
        // The same filter as the list's and the schedule chart's.
        parts: {for (final g in shown) g.key: g},
        toolbar: [_filterButton()],
        now: now,
        layout: layout,
        days: _days,
        onRulerPress: writable ? _newRulerEvent : null,
        onRulerEvent: writable ? _editEvent : null,
        onPin: writable ? _pinLane : null,
        onClearPins: writable ? () => _write((s) => s.clearLanePins()) : null,
        onPlan: writable ? _plan : null,
        onDropCard: writable
            ? (g, lane, a, b) => _addSpan(g, a, b, lane: lane)
            : null,
        onSpan: writable ? _updateSpan : null,
        laneNames: widget.store?.lanes() ?? const [],
        onAddLane: writable ? () => _write((s) => s.addLane()) : null,
        onEditLane: writable
            ? (lane, {name, remove = false}) => _write(
                (s) => remove ? s.removeLane(lane) : s.renameLane(lane, name),
              )
            : null,
      ),
      AppView.register => RegisterView(
        now: now,
        layout: layout,
        reader: widget.reader,
        roles: _roles,
        onCreateClient: writable
            ? (name) {
                var id = 0;
                _write((s) => id = s.addClient(name));
                return id;
              }
            : null,
        onCreateWork: writable
            ? (title, client, preset) {
                var id = 0;
                _write(
                  (s) => id = s.createWork(
                    title,
                    clientId: client,
                    presetId: preset,
                  ),
                );
                return id;
              }
            : null,
        onEditPresets: () => _select(AppView.settings),
        onCreateEpisode: writable
            ? (work, typed) {
                var id = 0;
                // The store keeps the typed number's value (#07 → 7).
                _write((s) => id = s.addEpisode(work, typed));
                return id;
              }
            : null,
        onClientColor: writable
            ? (id, argb) => _write((s) => s.setClientColor(id, argb))
            : null,
        onWorkColor: writable
            ? (id, argb) => _write((s) => s.setWorkColor(id, argb))
            : null,
        onWrite: writable ? _write : null,
        onUndo: _undo,
        onRegister: writable
            ? (cuts, items) {
                var done = (tasks: <int>[], skipped: <String>[]);
                // One write, one undo step, for the whole form.
                _write((s) {
                  final all = [
                    for (final d in cuts) register(s, d),
                    for (final d in items) registerItems(s, d),
                  ];
                  done = (
                    tasks: [for (final r in all) ...r.tasks],
                    skipped: [for (final r in all) ...r.skipped],
                  );
                });
                return done;
              }
            : null,
        preview: switch (widget.store) {
          final store? => (episode, cuts, stages) => registrationPreview(
            store,
            episodeId: episode,
            cuts: cuts,
            stages: stages,
          ),
          null => null,
        },
      ),
      AppView.stats => StatsView(
        now: now,
        layout: layout,
        reader: widget.reader,
        visible: _view == AppView.stats,
        refresh: _refresh,
        clientId: _filter.clientId,
        workId: _filter.workId,
        clients: _clients,
        filter: _filterButton(),
      ),
      AppView.settings => SettingsView(
        now: now,
        store: widget.store,
        reader: widget.reader,
        paces: _paces,
        refresh: _refresh,
        onChanged: () => _reloadAll(drawn: true),
        roles: _roles,
        onUndo: widget.store == null ? null : _undo,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = ScreenLayout.of(
          constraints.maxWidth,
          constraints.maxHeight,
        );
        final selectionBar = SelectionBar(
          selection: _selection,
          onApply: widget.store == null ? null : _apply,
          onHold: widget.store == null
              ? null
              : () => unawaited(_toggleHold(_pickedTasks)),
          onHandOff: widget.store == null ? null : _handOff,
          onDue: widget.store == null ? null : () => unawaited(_dueForPicked()),
          onHandedIn: widget.store == null
              ? null
              : () => unawaited(_handedInForPicked()),
          anyHandedIn: () => _pickedTasks.any((t) => t.handedIn[1] != null),
          onArchive: widget.store == null ? null : _archive,
          allArchived: () {
            final p = _pickedTasks;
            return p.isNotEmpty && p.every((t) => t.archived);
          },
          onDelete: widget.store == null ? null : () => unawaited(_delete()),
          onEdit: widget.store == null ? null : () => unawaited(_edit()),
          canEdit: () => oneBundle(_pickedTasks),
          onShare: widget.store == null ? null : _share,
          share: () => shareActionFor(_pickedTasks),
          onRename: widget.store == null ? null : () => unawaited(_renameCut()),
          onTakeOut: widget.store == null ? null : _takeOut,
          cutCount: () => pickedCuts(_pickedTasks).length,
          allHandedOff: () {
            final p = _pickedTasks;
            return p.isNotEmpty && p.every((t) => t.handedOff);
          },
          allWaiting: () {
            final open = _pickedTasks.where((t) => t.status.isOpen);
            return open.isNotEmpty && open.every((t) => t.waiting);
          },
        );
        // Status bar text follows the theme: dark on light, light on dark
        // (iOS and Android both read this).
        final dark = Theme.of(context).brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(statusBarColor: Colors.transparent),
          child: ClockScope(
            clock: widget.clock,
            child: AppKeys(
              runs: {
                ShortcutAction.undo: _undo,
                ShortcutAction.redo: _redo,
                ...?_fileKeys(context),
              },
              child: Scaffold(
                body: SafeArea(
                  bottom: false,
                  child: Column(
                    children: [
                      _TopBar(
                        title: widget.session == null
                            ? null
                            : ValueListenableBuilder<RemoteCheck?>(
                                valueListenable:
                                    widget.remote ??
                                    ValueNotifier<RemoteCheck?>(null),
                                builder: (context, remote, _) => Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: DocumentMenu(
                                        session: widget.session!,
                                        picker: widget.picker,
                                        remote: remote,
                                        recheck: SaveState.recheckOf(
                                          widget.session!,
                                          widget.remote,
                                        ),
                                      ),
                                    ),
                                    if ((widget.reader, widget.deviceId) case (
                                      final r?,
                                      final id?,
                                    ))
                                      OtherDevices(
                                        reader: r,
                                        self: id,
                                        now: widget.clock,
                                        refresh: _refresh,
                                      ),
                                  ],
                                ),
                              ),
                        undo: switch (_history) {
                          final h? => UndoButtons(
                            history: h,
                            onUndo: _undo,
                            onRedo: _redo,
                          ),
                          null => null,
                        },
                      ),
                      Expanded(
                        child: IndexedStack(
                          index: _view.index,
                          sizing: StackFit.expand,
                          children: [
                            // Only the tab in sight is built again; the
                            // others keep what they last showed until
                            // they are shown.
                            for (final v in AppView.values)
                              _WhenShown(
                                key: ValueKey(v),
                                shown: v == _view,
                                builder: () => _viewFor(v, layout),
                              ),
                          ],
                        ),
                      ),
                      // The picked items' tools, above the timer, only
                      // while something is picked (유저 2026-11-29, as the
                      // file apps' bottom bars).
                      ListenableBuilder(
                        listenable: _selection,
                        builder: (context, _) => _selection.isEmpty
                            ? const SizedBox.shrink()
                            : _PickBar(child: selectionBar),
                      ),
                      _timerBar(),
                    ],
                  ),
                ),
                bottomNavigationBar: _BottomBar(
                  child: ViewSwitcher(
                    key: const Key('view-switch'),
                    current: _view,
                    onSelect: _select,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({this.title, this.undo});

  /// ↶ ↷ on the right.
  final Widget? undo;

  /// The document's name and file menu, after the app name.
  final Widget? title;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          // The app's name whole, always; the document's name gives way.
          child: Row(
            spacing: 10,
            children: [
              const Text(
                'Anisched',
                key: Key('app-name'),
                maxLines: 1,
                softWrap: false,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              Expanded(
                child: Align(alignment: Alignment.centerLeft, child: title),
              ),
              ?undo,
            ],
          ),
        ),
      ),
    );
  }
}

/// The bar of the picked items' tools, over the timer.
class _PickBar extends StatelessWidget {
  const _PickBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      key: const Key('pick-bar'),
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: child,
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: SizedBox(height: 44, child: child),
        ),
      ),
    );
  }
}

/// Row of view buttons sharing the full width. The current one is marked
/// by its fill colour only.
class ViewSwitcher extends StatelessWidget {
  const ViewSwitcher({
    super.key,
    required this.current,
    required this.onSelect,
  });

  final AppView current;
  final ValueChanged<AppView> onSelect;

  @override
  Widget build(BuildContext context) {
    final buttons = [
      for (final v in AppView.values)
        _ViewButton(
          key: Key('view-tab-${v.name}'),
          view: v,
          selected: v == current,
          onTap: () => onSelect(v),
        ),
    ];
    return Row(
      spacing: 4,
      children: [for (final b in buttons) Expanded(child: b)],
    );
  }
}

class _ViewButton extends StatelessWidget {
  const _ViewButton({
    super.key,
    required this.view,
    required this.selected,
    required this.onTap,
  });

  final AppView view;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final ink = Theme.of(context).colorScheme.onSurface;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? c.selected : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          hoverColor: c.hover,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40, minWidth: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Center(
                widthFactor: 1,
                child: switch (view.icon) {
                  final icon? => Tooltip(
                    message: view.label,
                    child: Icon(
                      icon,
                      size: 20,
                      color: selected ? ink : c.muted,
                    ),
                  ),
                  null => _TabWord(view.label, color: selected ? ink : c.muted),
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A tab's word: on one line when it fits; a word of two parts that does
/// not (「작업 예정」 on a phone) wraps to two short lines rather than be
/// cut; anything still too long condenses ([FitText]).
class _TabWord extends StatelessWidget {
  const _TabWord(this.word, {required this.color});

  final String word;
  final Color color;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final style = TextStyle(fontSize: 14, color: color);
      final cut = word.indexOf(' ');
      if (cut < 0 || widestText(context, [word], style) <= box.maxWidth) {
        return FitText(word, textAlign: TextAlign.center, style: style);
      }
      final small = style.copyWith(fontSize: 12, height: 1.15);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FitText(
            word.substring(0, cut),
            textAlign: TextAlign.center,
            style: small,
          ),
          FitText(
            word.substring(cut + 1),
            textAlign: TextAlign.center,
            style: small,
          ),
        ],
      );
    },
  );
}

/// A tab of the shell's stack: built again only while [shown]. Hidden,
/// it keeps the widgets it last built — a write rebuilds the tab in
/// sight alone, and a hidden one catches up the moment it is shown.
class _WhenShown extends StatefulWidget {
  const _WhenShown({super.key, required this.shown, required this.builder});

  final bool shown;
  final Widget Function() builder;

  @override
  State<_WhenShown> createState() => _WhenShownState();
}

class _WhenShownState extends State<_WhenShown> {
  Widget? _last;

  @override
  Widget build(BuildContext context) =>
      widget.shown ? _last = widget.builder() : _last ??= widget.builder();
}
