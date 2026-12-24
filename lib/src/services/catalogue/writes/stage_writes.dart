import '../../../models/catalogue.dart';
import '../reads/work_reads.dart';
import 'transactions.dart';

/// A work's own stage list.
mixin StageWrites on Transactions, WorkReads {
  /// Adds a stage to a work's own list, at the end or before
  /// [beforeStageId], and returns its id. Presets are not touched.
  int addStage(int workId, String name, {int? beforeStageId}) =>
      transaction(() {
        name = _stageName(workId, name);
        final ids = [for (final s in stages(workId)) s.id];
        var at = ids.length;
        if (beforeStageId != null) {
          at = ids.indexOf(beforeStageId);
          if (at < 0) {
            throw ArgumentError.value(beforeStageId, 'beforeStageId');
          }
        }
        db.execute(
          'INSERT INTO work_stages (work_id, name, position, kind) '
          'VALUES (?, ?, 0, ?);',
          [workId, name, defaultStageKind(name).name],
        );
        final id = db.lastInsertRowId;
        _setOrder([...ids.take(at), id, ...ids.skip(at)]);
        return id;
      });

  /// Changes how [stageId]'s work is registered; work already made stays
  /// as it is.
  void setStageKind(int stageId, StageKind kind) => db.execute(
    'UPDATE work_stages SET kind = ? WHERE id = ?;',
    [kind.name, stageId],
  );

  /// Renames a stage of a work. Its tasks follow (they hold the stage, not
  /// the name). Roles and presets name stages by name: the old name in
  /// them becomes the new one too (유저 2026-12-01), in the same write —
  /// seeded ones alike; a role or preset that has the new name already
  /// keeps it once. Other works' stages of the old name stay as they are.
  void renameStage(int stageId, String name) => transaction(() {
    final work = workOfStage(stageId);
    if (work == null) return;
    final old =
        db.select('SELECT name FROM work_stages WHERE id = ?;', [
              stageId,
            ]).single['name']
            as String;
    final v = _stageName(work, name, except: stageId);
    db.execute('UPDATE work_stages SET name = ? WHERE id = ?;', [v, stageId]);
    if (v == old) return;
    for (final (table, owner) in const [
      ('role_stages', 'role_id'),
      ('stage_preset_items', 'preset_id'),
    ]) {
      final column = table == 'role_stages' ? 'stage_name' : 'name';
      db
        // Where the new name is there already, the old one just goes.
        ..execute(
          'DELETE FROM $table WHERE $column = ?1 AND $owner IN '
          '(SELECT $owner FROM $table WHERE $column = ?2);',
          [old, v],
        )
        ..execute('UPDATE $table SET $column = ?2 WHERE $column = ?1;', [
          old,
          v,
        ]);
    }
  });

  /// Puts a work's live stages in the order of [stageIds], which must be
  /// exactly those stages.
  void reorderStages(int workId, List<int> stageIds) => transaction(() {
    final live = {for (final s in stages(workId)) s.id};
    if (stageIds.length != live.length || !live.containsAll(stageIds)) {
      throw ArgumentError('Give every live stage of the work exactly once.');
    }
    _setOrder(stageIds);
  });

  void _setOrder(List<int> stageIds) {
    for (var i = 0; i < stageIds.length; i++) {
      db.execute('UPDATE work_stages SET position = ? WHERE id = ?;', [
        i,
        stageIds[i],
      ]);
    }
  }

  /// [name] trimmed, when it names a stage of [workId] once: not blank,
  /// and no other live stage of the work has it (stages are found by name
  /// when registering and by roles). Throws [ArgumentError] otherwise.
  String _stageName(int workId, String name, {int? except}) {
    final v = name.trim();
    if (v.isEmpty) throw ArgumentError.value(name, 'name', 'blank');
    final taken = db.select(
      'SELECT 1 FROM work_stages WHERE work_id = ? AND name = ? '
      'AND archived_at IS NULL AND id IS NOT ?;',
      [workId, v, except],
    );
    if (taken.isNotEmpty) {
      throw ArgumentError.value(name, 'name', 'the work has this stage');
    }
    return v;
  }
}
