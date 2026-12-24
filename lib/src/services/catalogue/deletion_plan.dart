import 'package:sqlite3/common.dart';

/// What deleting a set of tasks takes away: the tasks that exist, and the
/// cuts, items, parts, episodes and works left empty by them — each
/// a JSON id list, for `json_each`. One reading serves both
/// `ArchiveReads.deletionSummary` and `DeleteWrites.deleteTasks`, so
/// the confirmation counts what the deletion does.
class DeletionPlan {
  DeletionPlan._(
    this.tasks,
    this.cuts,
    this.items,
    this.parts,
    this.episodes,
    this.works,
  );

  factory DeletionPlan.of(CommonDatabase db, String ids) {
    String list(String select, List<Object?> args) =>
        db
                .select(
                  "SELECT COALESCE(json_group_array(id), '[]') AS ids "
                  'FROM ($select);',
                  args,
                )
                .first['ids']
            as String;
    const inList1 = 'IN (SELECT value FROM json_each(?1))';
    const inList2 = 'IN (SELECT value FROM json_each(?2))';
    final tasks = list('SELECT id FROM tasks WHERE id $inList1', [ids]);
    final cuts = list(
      'SELECT c.id FROM cuts c '
      'WHERE c.id IN (SELECT cut_id FROM tasks WHERE id $inList1) '
      'AND NOT EXISTS (SELECT 1 FROM tasks t WHERE t.cut_id = c.id '
      'AND t.id NOT $inList1)',
      [tasks],
    );
    final items = list(
      'SELECT sb.id FROM items sb '
      'WHERE sb.id IN (SELECT item_id FROM tasks WHERE id $inList1) '
      'AND NOT EXISTS (SELECT 1 FROM tasks t WHERE t.item_id = sb.id '
      'AND t.id NOT $inList1)',
      [tasks],
    );
    final parts = list(
      'SELECT p.id FROM parts p '
      'WHERE p.id IN (SELECT part_id FROM cuts WHERE id $inList1) '
      'AND NOT EXISTS (SELECT 1 FROM cuts c WHERE c.part_id = p.id '
      'AND c.id NOT $inList1)',
      [cuts],
    );
    final episodes = list(
      'SELECT e.id FROM episodes e '
      'WHERE e.id IN (SELECT episode_id FROM cuts WHERE id $inList1 '
      'UNION SELECT episode_id FROM items WHERE id $inList2) '
      'AND NOT EXISTS (SELECT 1 FROM cuts c WHERE c.episode_id = e.id '
      'AND c.id NOT $inList1) '
      'AND NOT EXISTS (SELECT 1 FROM items sb '
      'WHERE sb.episode_id = e.id AND sb.id NOT $inList2)',
      [cuts, items],
    );
    final works = list(
      'SELECT w.id FROM works w '
      'WHERE w.id IN (SELECT work_id FROM episodes WHERE id $inList1) '
      'AND NOT EXISTS (SELECT 1 FROM episodes e WHERE e.work_id = w.id '
      'AND e.id NOT $inList1)',
      [episodes],
    );
    return DeletionPlan._(tasks, cuts, items, parts, episodes, works);
  }

  final String tasks;
  final String cuts;
  final String items;
  final String parts;
  final String episodes;
  final String works;

  static List<int> _ids(String json) => [
    for (final s in json.substring(1, json.length - 1).split(','))
      if (s.isNotEmpty) int.parse(s),
  ];

  Set<int> get taskIds => _ids(tasks).toSet();
  int get cutCount => _ids(cuts).length;
  List<int> get partIds => _ids(parts);
  List<int> get episodeIds => _ids(episodes);
  List<int> get workIds => _ids(works);
}
