import '../../../models/progress.dart';
import '../catalogue_db.dart';
import '../values.dart';

/// The deadline's revisions (1st, 2nd …).
mixin DueReads on CatalogueDb {
  /// Every revision of [target]'s deadline, first first.
  List<DueRevision> dueRevisions(DueTarget target) {
    final (where, args) = dueWhere(target);
    return [
      for (final r in db.select(
        'SELECT revision, due_at, created_at FROM due_revisions '
        'WHERE $where ORDER BY revision;',
        args,
      ))
        (
          revision: r['revision'] as int,
          dueAt: utcOf(r['due_at'] as int),
          createdAt: utcOf(r['created_at'] as int),
        ),
    ];
  }
}

/// The WHERE for the revisions of [target], and what it binds.
(String, List<Object?>) dueWhere(DueTarget target) => target.taskId != null
    ? ('task_id = ?', [target.taskId])
    : (
        'task_id IS NULL AND part_id = ? AND stage_id = ?',
        [target.partId, target.stageId],
      );
