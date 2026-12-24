import 'package:meta/meta.dart';
import 'package:sqlite3/common.dart';

import '../../../models/catalogue.dart';
import '../../../models/number_style.dart';
import '../../../models/progress.dart';
import '../catalogue_db.dart';

/// The tree the user files work under — clients, works, episodes, parts
/// and a work's stages — and the pickers' searches over it.
mixin WorkReads on CatalogueDb {
  /// The work's live stages in order, as (id, name).
  List<({int id, String name})> stages(int workId) => [
    for (final r in db.select(
      'SELECT id, name FROM work_stages '
      'WHERE work_id = ? AND archived_at IS NULL ORDER BY position, id;',
      [workId],
    ))
      (id: r['id'] as int, name: r['name'] as String),
  ];

  /// Each live stage of the work and how its work is registered.
  Map<int, StageKind> stageKinds(int workId) => {
    for (final r in db.select(
      'SELECT id, kind FROM work_stages '
      'WHERE work_id = ? AND archived_at IS NULL;',
      [workId],
    ))
      r['id'] as int: StageKind.fromDb(r['kind']),
  };

  /// The stages of [workId] that have had work — a task (put-away ones
  /// count) or an item: these cannot be deleted, only hidden.
  Set<int> stagesWithWork(int workId) =>
      stagesWithWorkWhere('work_id = ?', [workId]);

  /// The one rule of deleting a stage and [stagesWithWork]: the stages
  /// matching [where] (on `work_stages`) that a task or an item names.
  @protected
  Set<int> stagesWithWorkWhere(String where, List<Object?> args) => {
    for (final r in db.select(
      'SELECT id FROM work_stages s WHERE $where '
      'AND (EXISTS (SELECT 1 FROM tasks WHERE stage_id = s.id) '
      'OR EXISTS (SELECT 1 FROM items WHERE stage_id = s.id));',
      args,
    ))
      r['id'] as int,
  };

  /// The work [stageId] belongs to; null when there is no such stage.
  @protected
  int? workOfStage(int stageId) =>
      db.select('SELECT work_id FROM work_stages WHERE id = ?;', [
            stageId,
          ]).firstOrNull?['work_id']
          as int?;

  /// Whether the work numbers its cuts by scene (유저 2026-11-29: `S1 C001`;
  /// set once, every episode of the work follows).
  bool workUsesScenes(int workId) =>
      db.select('SELECT scenes FROM works WHERE id = ?;', [
        workId,
      ]).first['scenes'] ==
      1;

  List<ClientRow> clients() => [
    for (final r in db.select(
      'SELECT id, name, color, '
      '${_inUseSql(CatalogueKind.client, 'clients.id')} AS used FROM clients '
      'WHERE archived_at IS NULL '
      'ORDER BY name, id;',
    ))
      _clientRow(r),
  ];

  static ClientRow _clientRow(Row r, {String inUse = 'used'}) => (
    id: r['id'] as int,
    name: r['name'] as String,
    color: r['color'] as int?,
    inUse: r[inUse] == 1,
  );

  /// Live works, newest first.
  List<WorkRow> works() => [
    for (final r in db.select(
      'SELECT id, title, client_id, color, '
      '${_inUseSql(CatalogueKind.work, 'works.id')} AS in_use FROM works '
      'WHERE archived_at IS NULL ORDER BY created_at DESC, id DESC;',
    ))
      _workRow(r),
  ];

  static WorkRow _workRow(Row r) => (
    id: r['id'] as int,
    title: r['title'] as String,
    clientId: r['client_id'] as int?,
    color: r['color'] as int?,
    inUse: r['in_use'] == 1,
  );

  /// A work's live episodes in number order, numbers in the episode style.
  List<EpisodeRow> episodes(int workId) {
    final style = settings.episodeStyle;
    return [
      for (final r in db.select(
        'SELECT id, number, title, '
        '${_inUseSql(CatalogueKind.episode, 'episodes.id')} AS in_use '
        'FROM episodes '
        'WHERE work_id = ? AND archived_at IS NULL ORDER BY sort_key, id;',
        [workId],
      ))
        (
          id: r['id'] as int,
          number: shownNumber(r['number'] as String, style),
          title: r['title'] as String?,
          inUse: r['in_use'] == 1,
        ),
    ];
  }

  /// An episode's live parts in label order, with their live cut counts.
  List<PartRow> parts(int episodeId) => [
    for (final r in db.select(
      'SELECT p.id, p.label, p.planned_cut_count, '
      '(SELECT COUNT(*) FROM cuts c WHERE c.part_id = p.id '
      'AND c.archived_at IS NULL) AS cut_count, '
      '${_inUseSql(CatalogueKind.part, 'p.id')} AS in_use '
      'FROM parts p WHERE p.episode_id = ? AND p.archived_at IS NULL '
      'ORDER BY p.sort_key, p.id;',
      [episodeId],
    ))
      (
        id: r['id'] as int,
        label: r['label'] as String,
        plannedCutCount: r['planned_cut_count'] as int?,
        cutCount: r['cut_count'] as int,
        inUse: r['in_use'] == 1,
      ),
  ];

  /// Clients whose name contains [query] (any case; empty = all), most
  /// recently used first — by the latest activity on their works.
  List<ClientRow> searchClients(String query, {int limit = 50}) => [
    for (final r in db.select(
      '''
SELECT cl.id, cl.name, cl.color,
  (SELECT MAX(COALESCE(
     (SELECT MAX(MAX(COALESCE(t.submitted_at, 0), COALESCE(t.received_at, 0)))
      FROM work_stages s JOIN tasks t ON t.stage_id = s.id
      WHERE s.work_id = w.id), w.created_at))
   FROM works w WHERE w.client_id = cl.id AND w.archived_at IS NULL) AS used,
  ${_inUseSql(CatalogueKind.client, 'cl.id')} AS in_use
FROM clients cl
WHERE cl.archived_at IS NULL AND cl.name LIKE ? ESCAPE '\\'
ORDER BY used IS NULL, used DESC, cl.name, cl.id
LIMIT ?;''',
      [_like(query), limit],
    ))
      _clientRow(r, inUse: 'in_use'),
  ];

  /// Live works whose title contains [query] (any case; empty = all),
  /// optionally of one client, most recently used first — by the latest
  /// task activity, else when the work was made.
  List<WorkRow> searchWorks(String query, {int? clientId, int limit = 50}) => [
    for (final r in db.select(
      '''
SELECT w.id, w.title, w.client_id, w.color,
  COALESCE((SELECT MAX(MAX(COALESCE(t.submitted_at, 0),
                           COALESCE(t.received_at, 0)))
            FROM work_stages s JOIN tasks t ON t.stage_id = s.id
            WHERE s.work_id = w.id), w.created_at) AS used,
  ${_inUseSql(CatalogueKind.work, 'w.id')} AS in_use
FROM works w
WHERE w.archived_at IS NULL AND w.title LIKE ? ESCAPE '\\'
  AND (? IS NULL OR w.client_id = ?)
ORDER BY used DESC, w.id DESC
LIMIT ?;''',
      [_like(query), clientId, clientId, limit],
    ))
      _workRow(r),
  ];

  /// A work's episodes whose number or title contains [query], in number
  /// order.
  List<EpisodeRow> searchEpisodes(int workId, String query) {
    final q = query.trim().toLowerCase();
    return [
      for (final e in episodes(workId))
        if (e.number.toLowerCase().contains(q) ||
            (e.title ?? '').toLowerCase().contains(q))
          e,
    ];
  }

  /// A LIKE pattern matching [query] anywhere, with `%`, `_` and `\`
  /// taken literally.
  static String _like(String query) =>
      '%${query.trim().replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}')}%';

  /// Whether [id] of [kind] is in use — then it cannot be deleted, only
  /// archived: a client with a work, a work with an episode, an episode
  /// with a cut or item, a part with a cut. Archived ones count.
  bool inUse(CatalogueKind kind, int id) =>
      db.select('SELECT ${_inUseSql(kind, '?1')} AS used;', [
        id,
      ]).first['used'] ==
      1;

  /// SQL for "[kind] [id] is in use" ([id] an SQL expression).
  static String _inUseSql(CatalogueKind kind, String id) => switch (kind) {
    CatalogueKind.work => 'EXISTS (SELECT 1 FROM episodes WHERE work_id = $id)',
    CatalogueKind.episode =>
      'EXISTS (SELECT 1 FROM cuts WHERE episode_id = $id) '
          'OR EXISTS (SELECT 1 FROM items WHERE episode_id = $id)',
    CatalogueKind.part => 'EXISTS (SELECT 1 FROM cuts WHERE part_id = $id)',
    CatalogueKind.client =>
      'EXISTS (SELECT 1 FROM works WHERE client_id = $id)',
  };
}
