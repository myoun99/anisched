import 'package:anisched/src/models/cut_numbers.dart';
import 'package:anisched/src/models/lanes.dart';
import 'package:anisched/src/models/progress.dart';
import 'package:anisched/src/services/catalogue_store.dart';

/// What tests ask of one card or task, read the way the views get it
/// (the store has no read of its own for these).

/// The pace of [group] as of now: the one on its signals.
Pace? paceOf(CatalogueStore store, PartStageRow group) =>
    store.signals(includeDone: true)[group.key]?.pace;

/// A task's row, whatever its state.
TaskRow rowOf(CatalogueStore store, int taskId) => store
    .taskRows(includeDone: true, includeHandedOff: true)
    .firstWhere((t) => t.id == taskId);

/// The deadline in force for a task, and whether it is its part's.
({DateTime? dueAt, bool fromPart}) dueFor(CatalogueStore store, int taskId) {
  final row = rowOf(store, taskId);
  return (dueAt: row.dueAt, fromPart: row.dueFromPart);
}

/// Parts of what the views get, by themselves.
extension StoreReads on CatalogueStore {
  /// The calendar of the cards in hand ([board]'s).
  ({LaneLayout layout, List<String> unplaced}) calendarLayout({
    CalendarBasis basis = CalendarBasis.work,
  }) {
    final b = board(basis: basis);
    return (layout: b.layout, unplaced: b.unplaced);
  }

  /// The cards' signals ([board]'s).
  Map<String, GroupSignals> signals({bool includeDone = false}) =>
      board(includeDone: includeDone).signals;

  /// The "today" list ([dashboard]'s).
  TodayView today({int horizonDays = 4}) =>
      dashboard(horizonDays: horizonDays).today;

  /// Whether the user's row order is saved.
  bool get hasGroupOrder =>
      db.select('SELECT 1 FROM group_order LIMIT 1;').isNotEmpty;
}

/// A catalogue laid down in a line, on the store's own writes. (The app
/// registers through `register`, one block of the screen at a time.)
extension StoreFixtures on CatalogueStore {
  /// An episode and its cuts, as the user writes them (`C001~C020`),
  /// in a new part when [partLabel] is given.
  ({int episodeId, int? partId, List<int> cutIds}) addEpisodeWithCuts(
    int workId,
    String episodeNumber,
    String cuts, {
    String? partLabel,
  }) => batch(() {
    final numbers = parseCutNumbers(cuts).numbers;
    final ep = addEpisode(workId, episodeNumber);
    final part = partLabel == null
        ? null
        : addPart(ep, partLabel, plannedCutCount: numbers.length);
    final added = addCuts(ep, numbers, partId: part).added;
    return (episodeId: ep, partId: part, cutIds: added);
  });

  /// A task of [stageId] on every live cut of [partId] without one; the
  /// new tasks.
  List<int> addTasksForPart(int partId, int stageId) => batch(
    () => [
      for (final r in db.select(
        'SELECT c.id FROM cuts c WHERE c.part_id = ? '
        'AND c.archived_at IS NULL AND NOT EXISTS (SELECT 1 FROM tasks t '
        'WHERE t.cut_id = c.id AND t.stage_id = ? '
        'AND t.archived_at IS NULL) ORDER BY c.sort_key, c.id;',
        [partId, stageId],
      ))
        addTask(stageId, cutId: r['id'] as int),
    ],
  );

  /// A length on a cut, as documents of before 2026-12 may have one: the
  /// app shows it, and has no way to set it.
  void oldCutLength(int cutId, int? lengthMs) => db.execute(
    'UPDATE cuts SET length_ms = ? WHERE id = ?;',
    [lengthMs, cutId],
  );

  /// One task's own waiting setting ([setWaitingMany] of one).
  void setTaskWaiting(
    int taskId, {
    required bool waiting,
    String? reason,
    DateTime? until,
  }) =>
      setWaitingMany([taskId], waiting: waiting, reason: reason, until: until);
}
