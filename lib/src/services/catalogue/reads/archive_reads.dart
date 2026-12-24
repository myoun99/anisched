import 'package:sqlite3/common.dart';

import '../../../models/catalogue.dart';
import '../../../models/number_style.dart';
import '../catalogue_db.dart';
import '../deletion_plan.dart';
import '../values.dart';

/// What is put away, and what a deletion would take.
mixin ArchiveReads on CatalogueDb {
  /// Archived items, newest first, with a label to show: works by title,
  /// episodes by number, parts by label, cuts by number, items by
  /// label, tasks by "cut or item · stage", stages by name.
  List<({ArchiveKind kind, int id, String label, DateTime archivedAt})>
  archived() {
    // Each label is [pre] [episode] [cut] + post; numbers are shown in
    // the current styles here, not in SQL.
    final rows = db.select('''
SELECT 'work' AS kind, id, title AS pre, NULL AS ep, NULL AS cut, '' AS post,
    archived_at, NULL AS scene FROM works
  WHERE archived_at IS NOT NULL
UNION ALL SELECT 'episode', e.id, w.title, e.number, NULL, '', e.archived_at, NULL
  FROM episodes e JOIN works w ON w.id = e.work_id
  WHERE e.archived_at IS NOT NULL
UNION ALL SELECT 'part', p.id, NULL, e.number, NULL, ' ' || p.label,
    p.archived_at, NULL
  FROM parts p JOIN episodes e ON e.id = p.episode_id
  WHERE p.archived_at IS NOT NULL
UNION ALL SELECT 'cut', c.id, NULL, e.number, c.number, '', c.archived_at,
    c.scene
  FROM cuts c JOIN episodes e ON e.id = c.episode_id
  WHERE c.archived_at IS NOT NULL
UNION ALL SELECT 'item', sb.id, NULL, e.number, NULL, ' ' || sb.label,
    sb.archived_at, NULL
  FROM items sb JOIN episodes e ON e.id = sb.episode_id
  WHERE sb.archived_at IS NOT NULL
UNION ALL SELECT 'task', t.id, sb.label, NULL, c.number, ' · ' || s.name,
    t.archived_at, c.scene
  FROM tasks t JOIN work_stages s ON s.id = t.stage_id
  LEFT JOIN cuts c ON c.id = t.cut_id
  LEFT JOIN items sb ON sb.id = t.item_id
  WHERE t.archived_at IS NOT NULL
UNION ALL SELECT 'stage', s.id, w.title || ' · ' || s.name, NULL, NULL, '',
    s.archived_at, NULL
  FROM work_stages s JOIN works w ON w.id = s.work_id
  WHERE s.archived_at IS NOT NULL
ORDER BY 7 DESC, 1, 2;''');
    final cutStyle = settings.cutStyle;
    final episodeStyle = settings.episodeStyle;
    String label(Row r) {
      final ep = r['ep'] as String?;
      final cut = r['cut'] as String?;
      return [
            r['pre'] as String?,
            if (ep != null) shownNumber(ep, episodeStyle),
            if (cut != null) cutShown(r['scene'] as String?, cut, cutStyle),
          ].nonNulls.join(' ') +
          (r['post'] as String);
    }

    return [
      for (final r in rows)
        (
          kind: ArchiveKind.values.byName(r['kind'] as String),
          id: r['id'] as int,
          label: label(r),
          archivedAt: utcOf(r['archived_at'] as int),
        ),
    ];
  }

  /// What [deleteTasks] of [ids] would take away.
  DeletionSummary deletionSummary(Iterable<int> ids) {
    final plan = DeletionPlan.of(db, jsonIds(ids));
    final ms =
        db.select(
              'SELECT COALESCE(SUM(MAX(COALESCE(stopped_at, ?) - started_at, '
              '0)), 0) AS ms FROM work_intervals WHERE task_id $inJsonIds;',
              [nowMs(), plan.tasks],
            ).first['ms']
            as int;
    return (
      tasks: plan.taskIds.length,
      cuts: plan.cutCount,
      episodes: plan.episodeIds.length,
      works: plan.workIds.length,
      timerMinutes: ms ~/ Duration.millisecondsPerMinute,
    );
  }
}
