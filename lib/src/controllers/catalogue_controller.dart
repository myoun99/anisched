import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/clock.dart';
import '../models/catalogue.dart';
import '../models/dashboard.dart';
import '../models/lanes.dart';
import '../models/progress.dart';
import '../services/catalogue_reader.dart';
import '../services/catalogue_store.dart';
import '../services/undo_history.dart';
import 'chart_days.dart';
import 'chart_window.dart';
import 'episode_style.dart';
import 'selection.dart';
import 'view_filter.dart';

/// What every screen shows of the document, and the one way to change it:
/// the cards, signals, lanes and names last read, the shared filter and
/// selection, reading again after a write, drawing a change ahead of the
/// document's answer, and undo. Tells its listeners when any of it
/// changed. No widgets: a screen listens and draws.
class CatalogueController extends ChangeNotifier {
  CatalogueController({this.reader, this.store, this.clock = systemClock}) {
    _followStyle();
  }

  /// Reads the document off the main isolate; null: nothing to show.
  CatalogueReader? reader;

  /// Writes on the main isolate; null: read-only.
  CatalogueStore? store;

  Clock clock;

  bool get writable => store != null;

  /// The picked tasks, shared by every view.
  final selection = TaskSelection();

  /// The card opened in the charts, the same one in both.
  final opened = OpenCard();

  /// The cards, in the stored order.
  List<PartGroup> get groups => _groups;
  List<PartGroup> _groups = const [];

  /// Deadline and plan signals by card key.
  Map<String, GroupSignals> get signals => _signals;
  Map<String, GroupSignals> _signals = const {};

  /// Usual speeds by stage name.
  Map<String, StagePace> get paces => _paces;
  Map<String, StagePace> _paces = const {};

  /// The work chart's lanes; null until the first read.
  LaneLayout? get lanes => _lanes;
  LaneLayout? _lanes;

  /// The lanes' names, by lane (null: its number).
  List<String?> get laneNames => store?.lanes() ?? const [];

  /// Rest weekdays, days off and holidays, for the charts' backgrounds.
  ChartDays get days => _days;
  ChartDays _days = const ChartDays();

  /// Dated events by episode (null: on none).
  Map<int?, List<EventRow>> get events => _events;
  Map<int?, List<EventRow>> _events = const {};

  /// Events of one card, by its key.
  Map<String, List<EventRow>> get cardEvents => _cardEvents;
  Map<String, List<EventRow>> _cardEvents = const {};

  /// Works by id, clients by id, and the roles.
  Map<int, ({String title, int? clientId})> get works => _works;
  Map<int, ({String title, int? clientId})> _works = const {};

  /// The titles of the works with a card, by id.
  Map<int, String> get worksInHand {
    final has = {for (final g in _groups) g.workId};
    return {
      for (final MapEntry(key: id, value: w) in _works.entries)
        if (has.contains(id)) id: w.title,
    };
  }

  Map<int, ClientRow> get clients => _clients;
  Map<int, ClientRow> _clients = const {};
  List<RoleRow> get roles => _roles;
  List<RoleRow> _roles = const [];

  /// The first read has come back (an empty document is then truly empty).
  bool get loaded => _loads > 0;

  /// How many reads brought something new: who keeps an answer of its own
  /// ([TimerCut]) asks again when it moves.
  int get loads => _loads;
  int _loads = 0;

  /// Moves when the views that read for themselves (dashboard, statistics,
  /// settings) should read again.
  int get refresh => _refresh;
  int _refresh = 0;

  /// The shared filter: the list, both charts and the statistics.
  ViewFilter get filter => _filter;
  ViewFilter _filter = const ViewFilter();

  set filter(ViewFilter f) {
    final reload =
        f.showDone != _filter.showDone ||
        f.showHandedOff != _filter.showHandedOff ||
        f.showArchived != _filter.showArchived;
    _filter = f;
    notifyListeners();
    if (reload) unawaited(load());
  }

  /// Cards passing the filter as of [now], in the stored order.
  List<PartGroup> visible(DateTime now) {
    final clientOf = {for (final e in _works.entries) e.key: e.value.clientId};
    return [
      for (final g in _groups)
        if (_filter.matches(g, now, clientOf)) g,
    ];
  }

  /// The cards waiting for a place in the work chart that pass the filter
  /// as of [now], soonest deadline first.
  List<PartGroup> unplanned(DateTime now) {
    final by = {for (final g in visible(now)) g.key: g};
    return [for (final k in _board?.unplaced ?? const <String>[]) ?by[k]];
  }

  /// The picked tasks' rows, in the cards' order.
  List<TaskRow> get picked {
    final ids = selection.ids;
    return [
      for (final g in _groups)
        for (final t in g.tasks)
          if (ids.contains(t.id)) t,
    ];
  }

  /// The client of [g]'s work, if it has one.
  ClientRow? clientOf(PartGroup g) => _clients[_works[g.workId]?.clientId];

  // ---- what the filter hides ---------------------------------------------
  //
  // The cut on the timer and an open card stay in sight when the filter
  // hides them (just finished): their rows are then read from the
  // document, off the main isolate, once after each change.

  List<TaskRow> _hidden = const [];
  int? _hiddenOf;

  /// Every task, the ones the cards leave out too; the last ones read,
  /// until the document answers.
  List<TaskRow> _all() {
    if (_hiddenOf != _loads) {
      _hiddenOf = _loads;
      unawaited(_readHidden(_loads));
    }
    return _hidden;
  }

  Future<void> _readHidden(int of) async {
    final rows = await reader?.taskRows(
      includeDone: true,
      includeHandedOff: true,
      includeArchived: true,
    );
    if (_disposed || rows == null || _hiddenOf != of) return;
    _hidden = rows;
    notifyListeners();
  }

  /// Task [id] and its card, whatever the filter shows.
  (TaskRow, PartGroup)? taskOf(int id) {
    for (final g in _groups) {
      for (final t in g.tasks) {
        if (t.id == id) return (t, g);
      }
    }
    final row = _all().where((t) => t.id == id).firstOrNull;
    return row == null ? null : (row, cardOf(row.groupKey) ?? PartGroup([row]));
  }

  /// Card [key], whatever the filter shows; null: there is none (or not
  /// read yet).
  PartGroup? cardOf(String key) {
    for (final g in _groups) {
      if (g.key == key) return g;
    }
    final rows = [
      for (final t in _all())
        if (t.groupKey == key && !t.archived && !t.handedOff) t,
    ];
    return rows.isEmpty ? null : PartGroup(rows);
  }

  // ---- reading -----------------------------------------------------------

  /// The last board read and the document's stamp then ([load]).
  ScheduleBoard? _board;
  int? _revision;

  /// A write is waiting for its answer: the views that read for
  /// themselves ([refresh]) read again when it comes.
  bool _stale = false;
  bool _disposed = false;

  /// Reads the cards and names again; the last ones stay meanwhile.
  Future<void> load() async {
    final reader = this.reader;
    if (reader == null) return;
    // Events a few months either side (the chart scrolls).
    final today = calendarDay(clock());
    final from = today.subtract(const Duration(days: 120));
    final to = today.add(const Duration(days: 240));
    // Events of one card (its bar), by card key: loaded alongside.
    final cardsLoading = reader.cardEvents(from: from, to: to);
    // The cards, signals, lanes and paces in one read ([ScheduleBoard]);
    // the reader hands back the same answer while nothing was written.
    final (board, works, clients, roles, events, holidays, rest) = await (
      reader.board(
        // Archived work is often handed in: listed then too.
        includeDone: _filter.showDone || _filter.showArchived,
        includeHandedOff: _filter.showHandedOff,
        includeArchived: _filter.showArchived,
      ),
      reader.works(),
      reader.clients(),
      reader.roles(),
      reader.events(from: from, to: to),
      reader.holidays(from: from, to: to),
      reader.restDays(),
    ).wait;
    final cards = await cardsLoading;
    if (_disposed) return;
    // Nothing written since the last load: the screen already shows it.
    final store = this.store;
    final revision = store?.revision;
    if (loaded &&
        identical(board, _board) &&
        revision != null &&
        revision == _revision) {
      _stale = false;
      return;
    }
    _board = board;
    _revision = revision;
    if (_stale) _refresh++;
    _stale = false;
    _loads++;
    _events = events;
    _cardEvents = cards;
    _days = ChartDays(
      restWeekdays:
          store?.settings.restWeekdays ??
          const {DateTime.saturday, DateTime.sunday},
      daysOff: [for (final d in rest) DaysOff(d.date)],
      holidays: store == null || store.settings.showHolidays
          ? {for (final h in holidays) h.date: h.name}
          : const {},
      events: events[null] ?? const [],
    );
    _works = {
      for (final w in works) w.id: (title: w.title, clientId: w.clientId),
    };
    _clients = {for (final c in clients) c.id: c};
    _roles = roles;
    _groups = board.groups;
    _signals = board.signals;
    _paces = {for (final p in board.paces) p.stageName: p};
    _lanes = board.layout;
    notifyListeners();
  }

  /// Every view reads the document again.
  ///
  /// The screen is told once, when the document answers — and once more
  /// right now only when something was [drawn] ahead of the answer (a
  /// row's new place, a setting's switch).
  void reload({bool drawn = false}) {
    _followStyle();
    if (reader == null) {
      _refresh++;
      notifyListeners();
      return;
    }
    _stale = true;
    if (drawn) notifyListeners();
    unawaited(load());
  }

  /// The views that read for themselves read again; the cards stay (a
  /// timer stretch corrected).
  void touch() {
    _refresh++;
    notifyListeners();
  }

  void _followStyle() {
    if (store case final s?) episodeStyle.value = s.settings.episodeStyle;
  }

  // ---- writing -----------------------------------------------------------

  /// Runs one write on the store — all or nothing, and one undo step —
  /// then reads again. [drawn]: what it changes shows already
  /// ([drawOrder], [drawPin], [drawDates]).
  void write(void Function(CatalogueStore store) body, {bool drawn = false}) {
    final store = this.store;
    if (store == null) return;
    store.batch(() => body(store));
    reload(drawn: drawn);
  }

  /// The document's undo history (every write is a step), if recorded.
  UndoHistory? get history => store == null ? null : UndoHistory.of(store!.db);

  void undo() {
    if (history?.undo() ?? false) reload();
  }

  void redo() {
    if (history?.redo() ?? false) reload();
  }

  // ---- drawn ahead of the document's answer ------------------------------
  //
  // Each puts a change where the document will put it, for the [write]
  // (drawn) that follows: the answer, the same, then moves nothing.

  /// The cards in a new order: [shownKeys] as shown now, hidden cards
  /// keeping their slots. Returns every card's key in that order.
  List<String> drawOrder(List<String> shownKeys) {
    final shown = shownKeys.toSet();
    final next = shownKeys.iterator;
    final order = [
      for (final g in _groups)
        if (shown.contains(g.key)) (next..moveNext()).current else g.key,
    ];
    final byKey = {for (final g in _groups) g.key: g};
    _groups = [for (final k in order) ?byKey[k]];
    return order;
  }

  /// Bar [key] on [lane] (the overflow rows, if it overlaps a bar there).
  void drawPin(String key, int lane) {
    if (_lanes case final l? when l.laneOf.containsKey(key)) {
      _lanes = lanesWithPin(l, key, lane);
    }
  }

  /// Bar [key] on its new dates (the overflow rows, if it now overlaps a
  /// bar of its lane).
  void drawDates(String key, DateTime start, DateTime end) {
    if (_lanes case final l? when l.laneOf.containsKey(key)) {
      _lanes = lanesWithDates(l, key, start, end.isBefore(start) ? start : end);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    selection.dispose();
    opened.dispose();
    super.dispose();
  }
}
