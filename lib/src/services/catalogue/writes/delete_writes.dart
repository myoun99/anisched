import '../../../models/card_key.dart';
import '../../../models/catalogue.dart';
import '../../../models/progress.dart';
import '../deletion_plan.dart';
import '../reads/work_reads.dart';
import '../values.dart';
import 'place_writes.dart';

/// Deleting for good (완전 삭제), and never leaving an empty shell.
mixin DeleteWrites on PlaceWrites, WorkReads {
  /// Deletes the tasks [ids] for good (완전 삭제), in one transaction, with
  /// everything that hangs off them: timer stretches, retakes, deadline
  /// revisions, the timer target; and, for a unit (part × stage, …) left
  /// with no task, its deadline, plan, kickoff, hold, lane pin and place
  /// in the order. A cut left with no task goes too, then a part with no
  /// cut, an episode with no cut or item, a work with no episode —
  /// no empty shells. Clients stay. Archived tasks count as tasks: what
  /// still has one stays.
  void deleteTasks(Iterable<int> ids) => transaction(() {
    final plan = DeletionPlan.of(db, jsonIds(ids));
    if (plan.taskIds.isEmpty) return;
    holdBeforeDates(worksOfTasks, [jsonIds(ids)]);
    if (plan.taskIds.contains(settings.timerTargetId)) {
      settings.timerTargetId = null;
    }
    // The units the tasks belonged to, read before the tasks go.
    final units = db.select(
      'SELECT t.id, t.stage_id, t.item_id, c.part_id, '
      'COALESCE(c.episode_id, i.episode_id) AS episode_id FROM tasks t '
      'LEFT JOIN cuts c ON c.id = t.cut_id '
      'LEFT JOIN items i ON i.id = t.item_id WHERE t.id $inJsonIds;',
      [plan.tasks],
    );
    for (final table in const ['work_intervals', 'retakes', 'due_revisions']) {
      db.execute('DELETE FROM $table WHERE task_id $inJsonIds;', [plan.tasks]);
    }
    db.execute('DELETE FROM tasks WHERE id $inJsonIds;', [plan.tasks]);
    for (final u in units) {
      final stage = u['stage_id'] as int;
      final part = u['part_id'] as int?;
      final episode = u['episode_id'] as int?;
      if (part != null) {
        if (!_unitHasTasks('c.part_id = ?', part, stage)) {
          _deletePartStage(part, stage);
        }
        continue;
      }
      final items = _itemsHaveTasks(episode!, stage);
      final loose = _unitHasTasks(
        'c.part_id IS NULL AND c.episode_id = ?',
        episode,
        stage,
      );
      if (!items) forgetPlace(_cardOf(episode, stage, items: true));
      if (!loose) forgetPlace(_cardOf(episode, stage, items: false));
      // The episode × stage card's events and spans go with its last work.
      if (!items && !loose) {
        for (final table in const ['events', 'plan_spans']) {
          db.execute(
            'DELETE FROM $table WHERE episode_id = ? AND part_id IS NULL '
            'AND stage_id = ?;',
            [episode, stage],
          );
        }
      }
    }
    db
      ..execute(
        'UPDATE cuts SET shared_with = NULL WHERE shared_with $inJsonIds;',
        [plan.cuts],
      )
      ..execute('DELETE FROM cuts WHERE id $inJsonIds;', [plan.cuts])
      ..execute('DELETE FROM items WHERE id $inJsonIds;', [plan.items]);
    plan.partIds.forEach(_deletePart);
    plan.episodeIds.forEach(_deleteEmptyEpisode);
    for (final work in plan.workIds) {
      db
        ..execute('DELETE FROM work_stages WHERE work_id = ?;', [work])
        ..execute('DELETE FROM works WHERE id = ?;', [work]);
    }
  });

  /// Deletes a client no work uses. Throws [StateError] when one does.
  void deleteClient(int id) => transaction(() {
    _checkUnused(CatalogueKind.client, id);
    db.execute('DELETE FROM clients WHERE id = ?;', [id]);
  });

  /// Deletes a work with no episode, and its stages. Throws [StateError]
  /// when it has one.
  void deleteWork(int id) => transaction(() {
    _checkUnused(CatalogueKind.work, id);
    db
      ..execute('DELETE FROM work_stages WHERE work_id = ?;', [id])
      ..execute('DELETE FROM works WHERE id = ?;', [id]);
  });

  /// Deletes an episode with no cut or item, with its (empty)
  /// parts, rates and events. Throws [StateError] when it has one.
  void deleteEpisode(int id) => transaction(() {
    _checkUnused(CatalogueKind.episode, id);
    _deleteEmptyEpisode(id);
  });

  /// Deletes a part with no cut, and its per-stage rows. Throws
  /// [StateError] when it has one.
  void deletePart(int id) => transaction(() {
    _checkUnused(CatalogueKind.part, id);
    holdBeforeDates(worksOfPart, [id]);
    _deletePart(id);
  });

  /// Deletes a stage of a work that never had work: no task (put-away ones
  /// count) and no item. With its rates, its cards' deadlines, plans and
  /// events. Throws [StateError] when it had work — archive it instead
  /// (`archive` with [ArchiveKind.stage]: hidden from the pickers, its
  /// tasks kept).
  void deleteStage(int stageId) => transaction(() {
    if (workOfStage(stageId) == null) return;
    if (stagesWithWorkWhere('id = ?', [stageId]).isNotEmpty) {
      throw StateError('stage $stageId has work; archive it instead.');
    }
    for (final table in _partStageTables) {
      db.execute('DELETE FROM $table WHERE stage_id = ?;', [stageId]);
    }
    for (final card in ['part:%', 'nopart:%', 'items:%']) {
      forgetPlaces('$card:$stageId');
    }
    db.execute('DELETE FROM work_stages WHERE id = ?;', [stageId]);
  });

  void _checkUnused(CatalogueKind kind, int id) {
    if (inUse(kind, id)) {
      throw StateError('${kind.name} $id is in use; archive it instead.');
    }
  }

  void _deleteEmptyEpisode(int episode) {
    for (final r in db.select('SELECT id FROM parts WHERE episode_id = ?;', [
      episode,
    ])) {
      _deletePart(r['id'] as int);
    }
    forgetPlaces('nopart:$episode:%');
    // Its events go by ON DELETE CASCADE.
    db.execute('DELETE FROM episodes WHERE id = ?;', [episode]);
  }

  /// Whether items of episode [episode] still have live work in [stage].
  bool _itemsHaveTasks(int episode, int stage) => db.select(
    'SELECT 1 FROM tasks t JOIN items i ON i.id = t.item_id '
    'WHERE i.episode_id = ? AND t.stage_id = ? LIMIT 1;',
    [episode, stage],
  ).isNotEmpty;

  /// Whether the cuts matching [where] (one `?`, [id]) still have a task
  /// of [stage], archived ones included.
  bool _unitHasTasks(String where, int id, int stage) => db.select(
    'SELECT 1 FROM tasks t JOIN cuts c ON c.id = t.cut_id '
    'WHERE $where AND t.stage_id = ? LIMIT 1;',
    [id, stage],
  ).isNotEmpty;

  /// A part left with no cut, and every per-stage row it has.
  void _deletePart(int part) {
    for (final table in _partStageTables) {
      db.execute('DELETE FROM $table WHERE part_id = ?;', [part]);
    }
    forgetPlaces('part:$part:%');
    db.execute('DELETE FROM parts WHERE id = ?;', [part]);
  }

  /// A part × stage left with no task: its deadline and revisions, plan,
  /// kickoff, hold and place.
  void _deletePartStage(int part, int stage) {
    for (final table in _partStageTables) {
      db.execute('DELETE FROM $table WHERE part_id = ? AND stage_id = ?;', [
        part,
        stage,
      ]);
    }
    forgetPlace(
      cardKey(stageId: stage, partId: part, episodeId: null, items: false),
    );
  }

  static const _partStageTables = [
    'events', // the card's events
    'part_stage_dues',
    'part_stage_plans',
    'plan_spans', // the card's plan spans
    'part_stage_kickoffs',
    'part_stage_waits',
    'due_revisions',
  ];

  static String _cardOf(int episode, int stage, {required bool items}) =>
      cardKey(stageId: stage, partId: null, episodeId: episode, items: items);
}
