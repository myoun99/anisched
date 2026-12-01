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
