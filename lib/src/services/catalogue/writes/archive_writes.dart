import 'package:sqlite3/common.dart';

import '../../../models/catalogue.dart';
import '../values.dart';
import 'place_writes.dart';

/// Putting away (보관) and bringing back.
mixin ArchiveWrites on PlaceWrites {
  /// Hides [id] of [kind] and everything beneath it from the views. The
  /// rows stay; [restore] brings them back.
  void archive(ArchiveKind kind, int id) {
    db.execute(
      'UPDATE ${kind.table} SET archived_at = ? '
      'WHERE id = ? AND archived_at IS NULL;',
      [nowMs(), id],
    );
  }

  /// Brings back an archived item. Throws [StateError] when a live item
  /// now takes its place (a cut number or a cut × stage reused since).
  void restore(ArchiveKind kind, int id) {
    if (kind == ArchiveKind.stage) {
      final taken = db.select(
        'SELECT 1 FROM work_stages s JOIN work_stages o '
        'ON o.work_id = s.work_id AND o.name = s.name AND o.id <> s.id '
        'WHERE s.id = ? AND o.archived_at IS NULL;',
        [id],
      );
      if (taken.isNotEmpty) {
        throw StateError(
          'Cannot restore stage $id: a live stage of the work has its name.',
        );
      }
    }
    try {
      db.execute('UPDATE ${kind.table} SET archived_at = NULL WHERE id = ?;', [
        id,
      ]);
    } on SqliteException catch (e) {
      if (_placeTaken(e)) {
        throw StateError(
          'Cannot restore ${kind.name} $id: a live one now uses its place.',
        );
      }
      rethrow;
    }
  }

  /// Puts the tasks [ids] away (보관) — a card or the selection tool's
  /// pick — out of every view, statistic, pace and timer list, as
  /// [archive] does for one. [restoreTasks] brings them back. Other units
  /// keep their lanes and order.
  void archiveTasks(Iterable<int> ids) => transaction(() {
    holdBeforeDates(worksOfTasks, [jsonIds(ids)]);
    db.execute(
      'UPDATE tasks SET archived_at = ? WHERE archived_at IS NULL '
      'AND id $inJsonIds;',
      [nowMs(), jsonIds(ids)],
    );
  });

  /// Brings archived tasks [ids] back, all or none. Throws [StateError]
  /// when a live task now holds the same cut × stage.
  void restoreTasks(Iterable<int> ids) => transaction(() {
    holdBeforeDates(worksOfTasks, [jsonIds(ids)]);
    try {
      db.execute('UPDATE tasks SET archived_at = NULL WHERE id $inJsonIds;', [
        jsonIds(ids),
      ]);
    } on SqliteException catch (e) {
      if (_placeTaken(e)) {
        throw StateError('Cannot restore: a live task now uses the place.');
      }
      rethrow;
    }
  });

  /// Whether [e] is a live row standing where the restored one was.
  static bool _placeTaken(SqliteException e) =>
      e.extendedResultCode == 2067 || e.resultCode == 19;
}
