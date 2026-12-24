import 'package:meta/meta.dart';
import 'package:sqlite3/common.dart';

import '../models/card_key.dart';
import '../models/catalogue.dart';
import '../models/cut_numbers.dart';
import '../models/lanes.dart';
import '../models/number_style.dart';
import '../models/progress.dart';
import 'catalogue/catalogue_reads.dart';
import 'catalogue/deletion_plan.dart';
import 'catalogue/reads/board_reads.dart';
import 'catalogue/reads/due_reads.dart';
import 'catalogue/values.dart';

/// Writes to the work catalogue that carry a rule beyond a plain INSERT:
/// default stages, natural sort keys, retake numbering, rate resolution.
class CatalogueStore extends CatalogueReads {
  CatalogueStore(super.db, {super.clock});

  /// Remembers [taskId] as the timer's target; null forgets it.
  void setTimerTarget(int? taskId) => settings.timerTargetId = taskId;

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
      if (e.extendedResultCode == 2067 || e.resultCode == 19) {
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
      if (e.extendedResultCode == 2067 || e.resultCode == 19) {
        throw StateError('Cannot restore: a live task now uses the place.');
      }
      rethrow;
    }
  });

  /// Adds a cut; [scene] as typed (`S1`), for a work with scenes.
  int addCut(
    int episodeId,
    String number, {
    int? lengthMs,
    int? partId,
    String? scene,
  }) {
    final v = cutKey(number);
    final s = sceneKey(scene);
    db.execute(
      'INSERT INTO cuts (episode_id, number, sort_key, length_ms, part_id, '
      'scene) VALUES (?, ?, ?, ?, ?, ?);',
      [episodeId, v, cutSortKeyIn(s, v), lengthMs, partId, s],
    );
    return db.lastInsertRowId;
  }

  /// Adds many cuts to an episode in one transaction — for example the
  /// numbers from [parseCutNumbers]. Numbers already live in the episode
  /// (by value: `C012` and `12` are one) are skipped and reported as
  /// typed, not duplicated. With [scene] (as typed: `S1`), the cuts are
  /// that scene's — `C001` of S1 and of S2 are two cuts.
  ({List<int> added, List<String> skipped}) addCuts(
    int episodeId,
    Iterable<String> numbers, {
    int? partId,
    int? lengthMs,
    String? scene,
  }) => transaction(() {
    final s = sceneKey(scene);
    final existing = {
      for (final r in db.select(
        'SELECT number FROM cuts WHERE episode_id = ? AND archived_at IS NULL '
        "AND COALESCE(scene, '') = ?;",
        [episodeId, s ?? ''],
      ))
        r['number'] as String,
    };
    final added = <int>[];
    final skipped = <String>[];
    final insert = db.prepare(
      'INSERT INTO cuts (episode_id, number, sort_key, length_ms, part_id, '
      'scene) VALUES (?, ?, ?, ?, ?, ?);',
    );
    final style = settings.cutStyle;
    try {
      for (final typed in numbers) {
        final n = storedNumber(typed, style);
        if (!existing.add(n)) {
          skipped.add(typed);
          continue;
        }
        insert.execute([episodeId, n, cutSortKeyIn(s, n), lengthMs, partId, s]);
        added.add(db.lastInsertRowId);
      }
    } finally {
      insert.close();
    }
    return (added: added, skipped: skipped);
  });

  /// Adds [count] cuts from [start] up to an episode in the cut style
  /// (see [addCuts]).
  ({List<int> added, List<String> skipped}) addCutRun(
    int episodeId, {
    required int start,
    required int count,
    int? partId,
    int? lengthMs,
  }) {
    final f = settings.cutStyle;
    return addCuts(
      episodeId,
      cutNumberRun(
        start: start,
        count: count,
        prefix: f.prefix,
        width: f.digits,
      ),
      partId: partId,
      lengthMs: lengthMs,
    );
  }

  /// Adds an episode and its cuts from what the user typed (see
  /// [parseCutNumbers]), optionally in a new part, in one transaction.
  /// Unreadable input changes nothing and throws [CutNumbersException].
  ({int episodeId, int? partId, List<int> cutIds}) addEpisodeWithCuts(
    int workId,
    String episodeNumber,
    String cuts, {
    String? partLabel,
    int? lengthMs,
  }) {
    final parsed = parseCutNumbers(cuts);
    if (!parsed.ok) throw CutNumbersException(parsed.errors);
    return transaction(() {
      final ep = addEpisode(workId, episodeNumber);
      final part = partLabel == null
          ? null
          : addPart(ep, partLabel, plannedCutCount: parsed.numbers.length);
      final added = addCuts(
        ep,
        parsed.numbers,
        partId: part,
        lengthMs: lengthMs,
      ).added;
      return (episodeId: ep, partId: part, cutIds: added);
    });
  }

  /// A work, its first episode and its cuts in one go — see [createWork]
  /// and [addEpisodeWithCuts].
  ({int workId, int episodeId, int? partId, List<int> cutIds})
  createWorkWithCuts(
    String title,
    String episodeNumber,
    String cuts, {
    int? clientId,
    int? presetId,
    String? partLabel,
  }) {
    final parsed = parseCutNumbers(cuts);
    if (!parsed.ok) throw CutNumbersException(parsed.errors);
    return transaction(() {
      final w = createWork(title, clientId: clientId, presetId: presetId);
      final r = addEpisodeWithCuts(
        w,
        episodeNumber,
        cuts,
        partLabel: partLabel,
      );
      return (
        workId: w,
        episodeId: r.episodeId,
        partId: r.partId,
        cutIds: r.cutIds,
      );
    });
  }

  /// Adds a named item of [stageId]'s work to an episode (유저
  /// 2026-11-29: 콘티 · a character for 캐릭터디자인 — work not per cut), at
  /// the end of that episode × stage's items. Its work is a task of the
  /// stage ([addTask] with `itemId`; [addItems] does both).
  int addItem(int episodeId, int stageId, String label) {
    db.execute(
      'INSERT INTO items (episode_id, stage_id, label, sort_key) '
      "SELECT ?1, ?2, ?3, printf('%010d', COALESCE(MAX(CAST(sort_key AS "
      'INTEGER)), 0) + 1) FROM items WHERE episode_id = ?1 AND stage_id = ?2;',
      [episodeId, stageId, label.trim()],
    );
    return db.lastInsertRowId;
  }

  /// Archives the given cuts (missing numbers picked on the grid); they
  /// can be restored.
  void removeCutIds(Iterable<int> cutIds) => transaction(() {
    for (final id in cutIds) {
      archive(ArchiveKind.cut, id);
    }
  });

  /// Takes missing numbers out of an episode (archives those cuts, so
  /// they can be restored). Returns the numbers that were not there.
  /// With [scene], that scene's numbers.
  List<String> removeCuts(
    int episodeId,
    Iterable<String> numbers, {
    String? scene,
  }) => transaction(() {
    final missing = <String>[];
    final key = cutKeys();
    for (final n in numbers) {
      db.execute(
        'UPDATE cuts SET archived_at = ? WHERE episode_id = ? '
        "AND number = ? AND COALESCE(scene, '') = ? "
        'AND archived_at IS NULL;',
        [nowMs(), episodeId, key(n), sceneKey(scene) ?? ''],
      );
      if (db.updatedRows == 0) missing.add(n);
    }
    return missing;
  });

  /// Marks cuts of one episode as one shared cut (겸용). Every cut keeps
  /// its own row, length and tasks; the views
  /// label them together as `C012-014`. A cut already in another shared
  /// group leaves it. Returns the group's first cut (by number).
  int linkSharedCuts(List<int> cutIds) => transaction(() {
    final ids = cutIds.toSet().toList();
    if (ids.length < 2) throw ArgumentError('A shared cut needs two cuts.');
    final rows = db.select(
      'SELECT id, episode_id FROM cuts WHERE id IN '
      '(${List.filled(ids.length, '?').join(', ')}) '
      'AND archived_at IS NULL ORDER BY sort_key, id;',
      ids,
    );
    if (rows.length != ids.length ||
        rows.map((r) => r['episode_id']).toSet().length != 1) {
      throw ArgumentError('Link live cuts of one episode only.');
    }
    for (final id in ids) {
      _leaveSharedGroup(id);
    }
    final head = rows.first['id'] as int;
    for (final r in rows.skip(1)) {
      db.execute('UPDATE cuts SET shared_with = ? WHERE id = ?;', [
        head,
        r['id'],
      ]);
    }
    return head;
  });

  /// Takes a cut out of its shared group; a group left with one cut
  /// dissolves.
  void unlinkSharedCut(int cutId) =>
      transaction(() => _leaveSharedGroup(cutId));

  void _leaveSharedGroup(int cutId) {
    final head =
        db.select(
              'SELECT COALESCE(shared_with, id) AS h FROM cuts WHERE id = ?;',
              [cutId],
            ).first['h']
            as int;
    if (head == cutId) {
      // The first cut leaves: the next one leads the rest.
      final rest = [
        for (final r in db.select(
          'SELECT id FROM cuts WHERE shared_with = ? ORDER BY sort_key, id;',
          [cutId],
        ))
          r['id'] as int,
      ];
      if (rest.isEmpty) return;
      db
        ..execute('UPDATE cuts SET shared_with = NULL WHERE id = ?;', [
          rest.first,
        ])
        ..execute('UPDATE cuts SET shared_with = ? WHERE shared_with = ?;', [
          rest.first,
          cutId,
        ]);
    } else {
      db.execute('UPDATE cuts SET shared_with = NULL WHERE id = ?;', [cutId]);
    }
  }

  /// Renames cuts in one go — swaps included (`C1`↔`C2`). Fails, changing
  /// nothing, if a new number is already used by another live cut.
  void renumberCuts(Map<int, String> newNumbers) => transaction(() {
    for (final id in newNumbers.keys) {
      db.execute('UPDATE cuts SET number = ? WHERE id = ?;', [
        '\$renumber\$$id',
        id,
      ]);
    }
    try {
      newNumbers.forEach(_rename);
    } on SqliteException {
      throw StateError('A new cut number is already in use.');
    }
  });

  void _rename(int cutId, String number) {
    final v = cutKey(number);
    final scene =
        db.select('SELECT scene FROM cuts WHERE id = ?;', [
              cutId,
            ]).first['scene']
            as String?;
    db.execute('UPDATE cuts SET number = ?, sort_key = ? WHERE id = ?;', [
      v,
      cutSortKeyIn(scene, v),
      cutId,
    ]);
  }

  /// Puts cuts in a part (or takes them out with null). The part must be
  /// in the cuts' episode.
  void setCutsPart(Iterable<int> cutIds, int? partId) => transaction(() {
    for (final id in cutIds) {
      db.execute(
        'UPDATE cuts SET part_id = ?1 WHERE id = ?2 AND (?1 IS NULL OR '
        'episode_id = (SELECT episode_id FROM parts WHERE id = ?1));',
        [partId, id],
      );
      if (db.updatedRows != 1) {
        throw ArgumentError('Cut $id is not in the part\'s episode.');
      }
    }
  });

  /// Sets or clears a cut's length (for per-second rates).
  void setCutLength(int cutId, int? lengthMs) => db.execute(
    'UPDATE cuts SET length_ms = ? WHERE id = ?;',
    [lengthMs, cutId],
  );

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
      if (!items) forgetPlace('items:$episode:$stage');
      if (!loose) forgetPlace('nopart:$episode:$stage');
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
  /// ([archive] with [ArchiveKind.stage]: hidden from the pickers, its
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

  /// Whether the cuts matching [where] (one `?`, [id]) still have a task
  /// of [stage], archived ones included.
  /// Whether items of episode [episode] still have live work in [stage].
  bool _itemsHaveTasks(int episode, int stage) => db.select(
    'SELECT 1 FROM tasks t JOIN items i ON i.id = t.item_id '
    'WHERE i.episode_id = ? AND t.stage_id = ? LIMIT 1;',
    [episode, stage],
  ).isNotEmpty;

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
    forgetPlace('part:$part:$stage');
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

  /// Puts an event on [date] (its local day), at [timeMinutes] past
  /// midnight or all day (null), on [episodeId]'s rows or on none.
  ///
  /// With [card] (a `PartGroup.key`), the event belongs to that card only
  /// (its episode comes from the card; [episodeId] is not needed).
  int addEvent({
    int? episodeId,
    String? card,
    required DateTime date,
    int? timeMinutes,
    required String title,
    String? note,
    bool rest = false,
  }) {
    final place = _eventPlace(episodeId, card);
    _checkEvent(timeMinutes, place.episode, rest);
    db.execute(
      'INSERT INTO events (episode_id, part_id, stage_id, day, time_min, '
      'title, note, rest) VALUES (?, ?, ?, ?, ?, ?, ?, ?);',
      [
        place.episode,
        place.part,
        place.stage,
        dayText(date),
        timeMinutes,
        title,
        note,
        if (rest) 1 else 0,
      ],
    );
    return db.lastInsertRowId;
  }

  /// Rewrites every field of event [id]. Its card stays unless [card]
  /// names another or [episodeId] moves it to another episode (then it is
  /// that episode's event).
  void updateEvent(
    int id, {
    int? episodeId,
    String? card,
    required DateTime date,
    int? timeMinutes,
    required String title,
    String? note,
    bool rest = false,
  }) {
    final place = _eventPlace(episodeId, card);
    _checkEvent(timeMinutes, place.episode, rest);
    db.execute(
      '''
UPDATE events SET
  part_id = CASE WHEN ?2 THEN ?3 WHEN episode_id IS ?1 THEN part_id END,
  stage_id = CASE WHEN ?2 THEN ?4 WHEN episode_id IS ?1 THEN stage_id END,
  episode_id = ?1, day = ?5, time_min = ?6, title = ?7, note = ?8, rest = ?9
WHERE id = ?10;''',
      [
        place.episode,
        if (card != null) 1 else 0,
        place.part,
        place.stage,
        dayText(date),
        timeMinutes,
        title,
        note,
        if (rest) 1 else 0,
        id,
      ],
    );
  }

  void deleteEvent(int id) =>
      db.execute('DELETE FROM events WHERE id = ?;', [id]);

  /// Days off from [start] to [end] (one day when null): one rest event
  /// per local day, all named [title] (empty: the view's own word).
  /// Answers their ids.
  List<int> addRestDays(DateTime start, {DateTime? end, String title = ''}) {
    final r = DaysOff(start, end);
    return transaction(
      () => [
        for (
          var d = r.start;
          !d.isAfter(r.end);
          d = d.add(const Duration(days: 1))
        )
          addEvent(date: d, title: title, rest: true),
      ],
    );
  }

  /// Where an event goes: the card's episode, part and stage, or just
  /// [episodeId]. Only part × stage and part-less cards take events.
  ({int? episode, int? part, int? stage}) _eventPlace(
    int? episodeId,
    String? card,
  ) {
    if (card == null) return (episode: episodeId, part: null, stage: null);
    final k = card.split(':');
    final ({int? episode, int? part, int? stage}) place;
    switch (k) {
      case ['part', final p, final st]:
        final part = int.parse(p);
        final row = db.select('SELECT episode_id FROM parts WHERE id = ?;', [
          part,
        ]);
        if (row.isEmpty) throw ArgumentError.value(card, 'card', 'no part');
        place = (
          episode: row.first['episode_id'] as int,
          part: part,
          stage: int.parse(st),
        );
      case ['nopart' || 'items', final e, final st]:
        place = (episode: int.parse(e), part: null, stage: int.parse(st));
      default:
        throw ArgumentError.value(card, 'card', 'not a part or episode card');
    }
    if (episodeId != null && episodeId != place.episode) {
      throw ArgumentError('Card $card is not on episode $episodeId.');
    }
    return place;
  }

  static void _checkEvent(int? minutes, int? episodeId, bool rest) {
    if (minutes != null) {
      RangeError.checkValueInInterval(minutes, 0, 24 * 60 - 1, 'timeMinutes');
    }
    if (rest && episodeId != null) {
      throw ArgumentError('A day off is an event of no episode.');
    }
  }

  /// Lets one bar be placed automatically again.
  void unpinLane(String key) {
    if (_spanId(key) case final id?) return moveSpanToLane(id, null);
    db.execute('DELETE FROM lane_pins WHERE group_key = ?;', [key]);
  }

  /// Lets every bar be placed automatically again.
  void clearLanePins() => db
    ..execute('DELETE FROM lane_pins;')
    ..execute('UPDATE plan_spans SET lane = NULL;');

  /// Adds a lane at the end; answers its index.
  int addLane({String? name}) => transaction(() {
    // Bars held past the lanes stay on the overflow rows.
    final count = settings.parallelLanes;
    db
      ..execute('UPDATE lane_pins SET lane = ? WHERE lane >= ?;', [
        overflowPin,
        count,
      ])
      ..execute('UPDATE plan_spans SET lane = ? WHERE lane >= ?;', [
        overflowPin,
        count,
      ]);
    final names = [...settings.laneNames, textOrNull(name)];
    settings
      ..parallelLanes = names.length
      ..laneNames = names;
    return names.length - 1;
  });

  /// Removes lane [index]: bars pinned to it are let go, bars pinned to
  /// later lanes move down one. The last lane cannot go.
  void removeLane(int index) => transaction(() {
    final names = settings.laneNames;
    RangeError.checkValidIndex(index, names, 'index');
    if (names.length == 1) throw StateError('The last lane cannot go.');
    db
      ..execute('DELETE FROM lane_pins WHERE lane = ?;', [index])
      ..execute(
        'UPDATE lane_pins SET lane = lane - 1 WHERE lane > ? AND lane < ?;',
        [index, overflowPin],
      )
      ..execute('UPDATE plan_spans SET lane = NULL WHERE lane = ?;', [index])
      ..execute(
        'UPDATE plan_spans SET lane = lane - 1 WHERE lane > ? AND lane < ?;',
        [index, overflowPin],
      );
    names.removeAt(index);
    settings
      ..parallelLanes = names.length
      ..laneNames = names;
  });

  /// Names lane [index]; null or blank leaves it unnamed.
  void renameLane(int index, String? name) {
    final names = settings.laneNames;
    RangeError.checkValidIndex(index, names, 'index');
    names[index] = textOrNull(name);
    settings.laneNames = names;
  }

  /// Saves the user's drag order: [groupKeys] (from [PartGroup.key]) in
  /// display order, replacing any earlier order. Units not listed fall
  /// after the listed ones, by deadline.
  void setGroupOrder(List<String> groupKeys) => transaction(() {
    db.execute('DELETE FROM group_order;');
    for (var i = 0; i < groupKeys.length; i++) {
      db.execute(
        'INSERT OR IGNORE INTO group_order (group_key, position) VALUES (?, ?);',
        [groupKeys[i], i],
      );
    }
  });

  /// "Sort automatically": drops the drag order, back to deadline order.
  void clearGroupOrder() => db.execute('DELETE FROM group_order;');

  /// Keeps everything where it is now (유저 2026-11-28: lines and row order
  /// change only when the user moves something or asks to sort): every
  /// calendar bar not pinned yet is pinned to the lane it shows on, and
  /// every unit without a saved place in the row order is added after the
  /// saved ones, in the order shown. Runs by itself before any date
  /// changes, so an edited bar or row stays put; new units find a free lane
  /// (or the end of the list) the first time they show, and are held from
  /// then on. [clearLanePins] and [clearGroupOrder] — the 「자동 정렬」
  /// buttons — let everything be placed afresh.
  void holdPlaces() => transaction(() => _hold(partGroups()));

  void _hold(List<PartGroup> groups) {
    final layout = layoutOf(groups, CalendarBasis.work).layout;
    for (final MapEntry(key: key, value: shown) in layout.laneOf.entries) {
      // Pinned already, or not worked on (held only while in hand).
      if (layout.pinned.contains(key) || layout.trailing.contains(key)) {
        continue;
      }
      // A bar on the overflow rows is held there, whatever the lane count.
      final lane = shown >= layout.lanes ? overflowPin : shown;
      if (_spanId(key) case final id?) {
        db.execute(
          'UPDATE plan_spans SET lane = ? WHERE id = ? AND lane IS NULL;',
          [lane, id],
        );
      } else {
        db.execute(
          'INSERT OR IGNORE INTO lane_pins (group_key, lane) VALUES (?, ?);',
          [key, lane],
        );
      }
    }
    final listed = {
      for (final r in db.select('SELECT group_key FROM group_order;'))
        r['group_key'] as String,
    };
    var next =
        db
                .select(
                  'SELECT COALESCE(MAX(position) + 1, 0) AS n FROM group_order;',
                )
                .first['n']
            as int;
    for (final g in groups) {
      if (listed.contains(g.key)) continue;
      db.execute(
        'INSERT INTO group_order (group_key, position) VALUES (?, ?);',
        [g.key, next++],
      );
    }
  }

  /// After a merge with another device's copy: bars the two copies put in
  /// one lane on the same days go to the overflow rows, the later one
  /// ([_settleLanes] — the rule of every write).
  void settleLanes() =>
      transaction(() => _settleLanes(barsOf(partGroups(), CalendarBasis.work)));

  /// Bars never share days in a lane (유저 2026-12-01): a bar of [spans]
  /// pinned to a lane where it would overlap another is pinned to the
  /// overflow rows instead, and stays there until the user drags it back
  /// — of the two, the one in [moved] (just adjusted or dropped), else
  /// the one that starts later (see [layoutLanes]).
  ///
  /// The trailing bars of [bars] (not worked on) are laid last and never
  /// push a bar in hand off its lane; their own pins are kept as they are.
  void _settleLanes(CalendarBars bars, {Set<String> moved = const {}}) {
    final pins = lanePins();
    final settled = settledPins(
      bars.spans,
      settings.parallelLanes,
      pinned: pins,
      moved: moved,
      trailing: bars.trailing,
    );
    for (final MapEntry(:key, value: lane) in settled.entries) {
      if (pins[key] != lane) writePin(key, lane);
    }
  }

  /// Pins a calendar bar ([Span.key]: a card's, or a plan span's) to
  /// [lane], as after a drag between lanes; a lane past the lane count is
  /// the overflow rows ([overflowPin]). Dropped where it would overlap a
  /// bar of that lane, it goes to the overflow rows instead (유저
  /// 2026-12-01: bars never share days in a lane).
  void pinLane(String key, int lane) => transaction(() {
    final stamp = revision;
    final inLanes = lane < settings.parallelLanes;
    writePin(key, inLanes ? lane : overflowPin);
    if (!inLanes) return;
    final kept = _barsSettled;
    final bars = kept != null && kept.revision == stamp
        ? kept.bars
        : barsOf(partGroups(), CalendarBasis.work);
    _settleLanes(bars, moved: {key});
    _barsSettled = (revision: revision, bars: bars);
  });

  void writePin(String key, int lane) {
    if (_spanId(key) case final id?) return moveSpanToLane(id, lane);
    db.execute(
      'INSERT INTO lane_pins (group_key, lane) VALUES (?, ?) '
      'ON CONFLICT (group_key) DO UPDATE SET lane = excluded.lane;',
      [key, lane],
    );
  }

  /// Pins span [id]'s bar to [lane]; null lets it be placed automatically.
  void moveSpanToLane(int id, int? lane) =>
      db.execute('UPDATE plan_spans SET lane = ? WHERE id = ?;', [lane, id]);

  /// A plan span's id from its bar's key (`span:<id>`), else null.
  static int? _spanId(String key) =>
      key.startsWith('span:') ? int.tryParse(key.substring(5)) : null;

  /// Drops the lane pin and manual order of the unit [key].
  void forgetPlace(String key) {
    db
      ..execute('DELETE FROM group_order WHERE group_key = ?;', [key])
      ..execute('DELETE FROM lane_pins WHERE group_key = ?;', [key]);
  }

  /// [forgetPlace] for every unit whose key matches the LIKE [pattern].
  void forgetPlaces(String pattern) {
    db
      ..execute('DELETE FROM group_order WHERE group_key LIKE ?;', [pattern])
      ..execute('DELETE FROM lane_pins WHERE group_key LIKE ?;', [pattern]);
  }

  /// The calendar's bars before this transaction's first date write, and
  /// those of the last settled state with its [revision] — the next write
  /// starts from them when nothing was written between.
  CalendarBars? _barsBefore;
  ({int revision, CalendarBars bars})? _barsSettled;

  /// The works whose dates this transaction changes; null once a write
  /// could not say (then every bar is read again).
  Set<int>? _dateWorks = {};

  /// Before a date changes: [holdPlaces], once per outermost transaction —
  /// unless everything is held already ([_placesHeldAlready]) — and the
  /// bars as they are, for [_settleAfterDates]. [works] is an SQL query
  /// (with [args]) for the works whose dates the write changes.
  void holdBeforeDates([String? works, List<Object?> args = const []]) {
    _dateWorks = works == null
        ? null
        : (_dateWorks?..addAll([
            for (final r in db.select(works, args))
              if (r.values.first case final int id) id,
          ]));
    if (_placesHeld) return;
    _placesHeld = true;
    final kept = _barsSettled;
    var bars = kept != null && kept.revision == revision ? kept.bars : null;
    if (!placesHeld) {
      final groups = partGroups();
      _hold(groups);
      bars = barsOf(groups, CalendarBasis.work);
    } else if (bars != null) {
      _barsBefore = bars;
      return;
    }
    bars ??= barsOf(partGroups(), CalendarBasis.work);
    // What shows is what is kept: bars overlapping in a lane already (a
    // document of the old rule) are settled before anything moves.
    _settleLanes(bars);
    _barsBefore = bars;
  }

  /// After the date writes of a transaction: a bar whose dates changed
  /// and now overlaps another in its lane goes to the overflow rows
  /// ([_settleLanes]) — part of the same write, so one undo step. Only
  /// the works the writes named are read again.
  void _settleAfterDates() {
    final before = _barsBefore;
    if (before == null) return;
    _barsBefore = null;
    final touched = _dateWorks;
    late final CalendarBars bars;
    if (touched == null) {
      bars = barsOf(partGroups(), CalendarBasis.work);
    } else {
      final spans = [
        for (final s in before.spans)
          if (!touched.contains(before.works[s.key])) s,
      ];
      final works = {
        for (final e in before.works.entries)
          if (!touched.contains(e.value)) e.key: e.value,
      };
      final trailing = {
        for (final k in before.trailing)
          if (works.containsKey(k)) k,
      };
      for (final work in touched) {
        final again = barsOf(partGroups(workId: work), CalendarBasis.work);
        spans.addAll(again.spans);
        works.addAll(again.works);
        trailing.addAll(again.trailing);
      }
      bars = (
        spans: spans,
        unplaced: const [],
        works: works,
        trailing: trailing,
      );
    }
    final was = {for (final s in before.spans) s.key: (s.start, s.end)};
    _settleLanes(
      bars,
      moved: {
        for (final s in bars.spans)
          if (was[s.key] != (s.start, s.end)) s.key,
      },
    );
    _barsSettled = (revision: revision, bars: bars);
  }

  // The works whose dates a write changes, for [holdBeforeDates].
  static const worksOfStage = 'SELECT work_id FROM work_stages WHERE id = ?;';
  static const worksOfTask =
      'SELECT s.work_id FROM tasks t '
      'JOIN work_stages s ON s.id = t.stage_id WHERE t.id = ?;';
  static const worksOfTasks =
      'SELECT DISTINCT s.work_id FROM tasks t '
      'JOIN work_stages s ON s.id = t.stage_id WHERE t.id $inJsonIds;';
  static const worksOfPart =
      'SELECT e.work_id FROM parts p '
      'JOIN episodes e ON e.id = p.episode_id WHERE p.id = ?;';
  static const worksOfSpan =
      'SELECT s.work_id FROM plan_spans sp '
      'LEFT JOIN tasks t ON t.id = sp.task_id '
      'JOIN work_stages s ON s.id = COALESCE(sp.stage_id, t.stage_id) '
      'WHERE sp.id = ?;';

  void holdBeforeDue(DueTarget target) => target.taskId != null
      ? holdBeforeDates(worksOfTask, [target.taskId])
      : holdBeforeDates(worksOfStage, [target.stageId]);

  /// Before a write to the plan of [at] (a [cardPlace]).
  void holdBeforeSpan(({int? part, int? episode, int? stage, int? task}) at) =>
      at.task != null
      ? holdBeforeDates(worksOfTask, [at.task])
      : holdBeforeDates(worksOfStage, [at.stage]);

  /// Adds a span to [card]'s plan (a [PartGroup.key], or `task:<id>` for a
  /// cut's own); [lane] pins its bar. Spans of one card may overlap — each
  /// stays its own bar. Answers its id.
  int addPlanSpan(String card, DateTime start, DateTime end, {int? lane}) {
    _checkSpan(start, end);
    final at = cardPlace(card);
    return transaction(() {
      holdBeforeSpan(at);
      db.execute(
        'INSERT INTO plan_spans (part_id, episode_id, stage_id, task_id, '
        'start_at, end_at, lane) VALUES (?, ?, ?, ?, ?, ?, ?);',
        [
          at.part,
          at.episode,
          at.stage,
          at.task,
          msOrNull(start),
          msOrNull(end),
          lane,
        ],
      );
      return db.lastInsertRowId;
    });
  }

  /// Moves span [id] to [start]..[end]; its bar keeps its lane.
  void updatePlanSpan(int id, DateTime start, DateTime end) {
    _checkSpan(start, end);
    transaction(() {
      holdBeforeDates(worksOfSpan, [id]);
      db.execute(
        'UPDATE plan_spans SET start_at = ?, end_at = ? WHERE id = ?;',
        [msOrNull(start), msOrNull(end), id],
      );
    });
  }

  void deletePlanSpan(int id) => transaction(() {
    holdBeforeDates(worksOfSpan, [id]);
    db.execute('DELETE FROM plan_spans WHERE id = ?;', [id]);
  });

  /// Makes a part × stage's plan one span; both null removes the plan.
  void setPartPlan(int partId, int stageId, {DateTime? start, DateTime? end}) =>
      _replacePlan('part:$partId:$stageId', start, end);

  /// One task's plan as one span: a cut's own inside its part; for an
  /// item or a cut outside any part, its card's (an episode × stage shares
  /// one plan). Both null removes it.
  void setTaskPlan(int taskId, {DateTime? start, DateTime? end}) {
    final r = db.select(
      'SELECT t.stage_id, c.part_id, COALESCE(c.episode_id, i.episode_id) '
      'AS episode_id FROM tasks t LEFT JOIN cuts c ON c.id = t.cut_id '
      'LEFT JOIN items i ON i.id = t.item_id WHERE t.id = ?;',
      [taskId],
    ).first;
    final card = r['part_id'] == null
        ? 'nopart:${r['episode_id']}:${r['stage_id']}'
        : 'task:$taskId';
    _replacePlan(card, start, end);
  }

  /// Replaces [card]'s spans with one ([start]..[end]); both null removes
  /// them all. The bar keeps the first span's lane.
  void _replacePlan(String card, DateTime? start, DateTime? end) {
    final at = cardPlace(card);
    final where = at.task != null
        ? 'task_id = ${at.task}'
        : at.part != null
        ? 'part_id = ${at.part} AND stage_id = ${at.stage}'
        : 'episode_id = ${at.episode} AND part_id IS NULL '
              'AND stage_id = ${at.stage}';
    transaction(() {
      holdBeforeSpan(at);
      final lane = db.select(
        'SELECT lane FROM plan_spans WHERE $where ORDER BY start_at, id '
        'LIMIT 1;',
      );
      if (start == null && end == null) {
        db.execute('DELETE FROM plan_spans WHERE $where;');
        return;
      }
      var (from, to) = (start, end);
      if (from == null || to == null) {
        // One end given: the other as the work bar showed it — the card's
        // plan (for a cut's own), else the kickoff and the deadline; a
        // start-only plan past the deadline is one day.
        final fb = _planFallback(at);
        from ??= fb.start ?? clock();
        to ??= fb.end ?? from;
        if (to.isBefore(from)) to = from;
      }
      _checkSpan(from, to);
      db.execute('DELETE FROM plan_spans WHERE $where;');
      start = from;
      end = to;
      db.execute(
        'INSERT INTO plan_spans (part_id, episode_id, stage_id, task_id, '
        'start_at, end_at, lane) VALUES (?, ?, ?, ?, ?, ?, ?);',
        [
          at.part,
          at.episode,
          at.stage,
          at.task,
          msOrNull(start),
          msOrNull(end),
          lane.firstOrNull?['lane'],
        ],
      );
    });
  }

  /// The start and end a one-sided plan of [at] takes: for a task, its
  /// card's plan, then its own kickoff and deadline, then its part's; for
  /// a card, its kickoff and deadline.
  ({DateTime? start, DateTime? end}) _planFallback(
    ({int? part, int? episode, int? stage, int? task}) at,
  ) {
    final r = db.select(switch (at) {
      (task: final int _, part: _, episode: _, stage: _) =>
        '''
SELECT COALESCE(
         (SELECT MIN(s.start_at) FROM plan_spans s
          WHERE (s.part_id = c.part_id AND s.stage_id = t.stage_id)
             OR (c.part_id IS NULL AND s.episode_id = c.episode_id
                 AND s.part_id IS NULL AND s.stage_id = t.stage_id)),
         t.kickoff_at, k.kickoff_at) AS s,
       COALESCE(
         (SELECT MAX(s.end_at) FROM plan_spans s
          WHERE (s.part_id = c.part_id AND s.stage_id = t.stage_id)
             OR (c.part_id IS NULL AND s.episode_id = c.episode_id
                 AND s.part_id IS NULL AND s.stage_id = t.stage_id)),
         t.due_at, d.due_at) AS e
FROM tasks t LEFT JOIN cuts c ON c.id = t.cut_id
LEFT JOIN part_stage_kickoffs k
  ON k.part_id = c.part_id AND k.stage_id = t.stage_id
LEFT JOIN part_stage_dues d ON d.part_id = c.part_id AND d.stage_id = t.stage_id
WHERE t.id = ${at.task};''',
      (part: final int p, task: _, episode: _, stage: final st) =>
        '''
SELECT (SELECT kickoff_at FROM part_stage_kickoffs
        WHERE part_id = $p AND stage_id = $st) AS s,
       (SELECT due_at FROM part_stage_dues
        WHERE part_id = $p AND stage_id = $st) AS e;''',
      (episode: final ep, stage: final st, part: _, task: _) =>
        '''
SELECT MIN(t.kickoff_at) AS s, MAX(t.due_at) AS e
FROM tasks t JOIN cuts c ON c.id = t.cut_id
WHERE c.episode_id = $ep AND c.part_id IS NULL AND t.stage_id = $st;''',
    });
    if (r.isEmpty) return (start: null, end: null);
    return (start: utcOrNull(r.first['s']), end: utcOrNull(r.first['e']));
  }

  static void _checkSpan(DateTime start, DateTime end) {
    if (end.isBefore(start)) {
      throw ArgumentError('A plan span cannot end before it starts.');
    }
  }

  /// Adds a preset with [stages] in order, and returns its id.
  int createPreset(String name, List<String> stages) => transaction(() {
    db.execute('INSERT INTO stage_presets (name) VALUES (?);', [name]);
    final id = db.lastInsertRowId;
    setPresetStages(id, stages);
    return id;
  });

  /// The user's own name: the seeded preset keeps it as typed from now on.
  void renamePreset(int presetId, String name) => db.execute(
    'UPDATE stage_presets SET name = ?, seed_key = NULL WHERE id = ?;',
    [name, presetId],
  );

  /// Replaces the preset's stages with [names], in order.
  void setPresetStages(int presetId, List<String> names) => transaction(() {
    db.execute('DELETE FROM stage_preset_items WHERE preset_id = ?;', [
      presetId,
    ]);
    for (var i = 0; i < names.length; i++) {
      db.execute(
        'INSERT INTO stage_preset_items (preset_id, name, position) '
        'VALUES (?, ?, ?);',
        [presetId, names[i], i],
      );
    }
  });

  /// Makes [presetId] the one preset new works use when none is chosen.
  void setDefaultPreset(int presetId) => transaction(() {
    db
      ..execute('UPDATE stage_presets SET is_default = 0 WHERE is_default = 1;')
      ..execute('UPDATE stage_presets SET is_default = 1 WHERE id = ?;', [
        presetId,
      ]);
    if (db.updatedRows != 1) {
      throw ArgumentError.value(presetId, 'presetId', 'no such preset');
    }
  });

  /// Deletes a preset. Works made from it keep their stages. The default
  /// preset cannot be deleted; make another the default first.
  void deletePreset(int presetId) => transaction(() {
    final rows = db.select(
      'SELECT is_default FROM stage_presets WHERE id = ?;',
      [presetId],
    );
    if (rows.isEmpty) return;
    if (rows.first['is_default'] == 1) {
      throw StateError('The default stage preset cannot be deleted.');
    }
    db
      ..execute('DELETE FROM stage_preset_items WHERE preset_id = ?;', [
        presetId,
      ])
      ..execute('DELETE FROM stage_presets WHERE id = ?;', [presetId]);
  });

  /// Adds a role at the end and returns its id.
  int createRole(String name, List<String> stageNames) => transaction(() {
    db.execute(
      'INSERT INTO roles (name, position) '
      'VALUES (?, (SELECT COALESCE(MAX(position), -1) + 1 FROM roles));',
      [name],
    );
    final id = db.lastInsertRowId;
    setRoleStages(id, stageNames);
    return id;
  });

  /// The user's own name: a seeded role keeps it as typed from now on.
  void renameRole(int roleId, String name) => db.execute(
    'UPDATE roles SET name = ?, seed_key = NULL WHERE id = ?;',
    [name, roleId],
  );

  /// Replaces a role's stage names, in order.
  void setRoleStages(int roleId, List<String> stageNames) => transaction(() {
    db.execute('DELETE FROM role_stages WHERE role_id = ?;', [roleId]);
    final names = stageNames.toSet().toList();
    for (var i = 0; i < names.length; i++) {
      db.execute(
        'INSERT INTO role_stages (role_id, stage_name, position) '
        'VALUES (?, ?, ?);',
        [roleId, names[i], i],
      );
    }
  });

  /// Puts the roles in the order of [roleIds] — every role, once each.
  void reorderRoles(List<int> roleIds) => transaction(() {
    final all = {for (final r in db.select('SELECT id FROM roles;')) r['id']};
    if (roleIds.length != all.length || !all.containsAll(roleIds)) {
      throw ArgumentError('Give every role exactly once.');
    }
    for (var i = 0; i < roleIds.length; i++) {
      db.execute('UPDATE roles SET position = ? WHERE id = ?;', [
        i,
        roleIds[i],
      ]);
    }
  });

  /// Deletes a role. The last one cannot go (유저 2026-12-01: the
  /// registration screen's stages come from the roles).
  void deleteRole(int roleId) => transaction(() {
    final rows = db.select('SELECT id FROM roles;');
    if (!rows.any((r) => r['id'] == roleId)) return;
    if (rows.length == 1) throw StateError('The last role cannot be deleted.');
    db
      ..execute('DELETE FROM role_stages WHERE role_id = ?;', [roleId])
      ..execute('DELETE FROM roles WHERE id = ?;', [roleId]);
  });

  /// Sets the part's deadline for a stage; its cut tasks follow it unless
  /// they carry their own.
  ///
  /// Corrects the deadline in force (its last revision; the first when
  /// there is none). A new revision — an extension — is [extendDue].
  void setPartDue(int partId, int stageId, DateTime dueAt) =>
      transaction(() => _setCurrentDue(DueTarget.part(partId, stageId), dueAt));

  /// Removes the part's deadline for a stage, every revision; its cuts
  /// keep their own.
  void clearPartDue(int partId, int stageId) => transaction(() {
    holdBeforeDates(worksOfStage, [stageId]);
    _deleteRevisions(DueTarget.part(partId, stageId));
    db.execute(
      'DELETE FROM part_stage_dues WHERE part_id = ? AND stage_id = ?;',
      [partId, stageId],
    );
  });

  /// Sets or clears one task's own production deadline (a cut's override
  /// of its part's).
  ///
  /// Like [setPartDue]: corrects the revision in force; null removes the
  /// task's own deadline, every revision.
  void setTaskDue(int taskId, DateTime? dueAt) => transaction(() {
    holdBeforeDates(worksOfTask, [taskId]);
    final target = DueTarget.task(taskId);
    if (dueAt == null) {
      _deleteRevisions(target);
      _syncDue(target);
    } else {
      _setCurrentDue(target, dueAt);
    }
  });

  /// A new revision of [target]'s deadline (the deadline was extended);
  /// it becomes the deadline in force. Answers its number.
  int extendDue(DueTarget target, DateTime dueAt) => transaction(() {
    holdBeforeDue(target);
    final (where, args) = dueWhere(target);
    final next =
        db
                .select(
                  'SELECT COALESCE(MAX(revision), 0) + 1 AS n '
                  'FROM due_revisions WHERE $where;',
                  args,
                )
                .first['n']
            as int;
    db.execute(
      'INSERT INTO due_revisions (part_id, stage_id, task_id, revision, '
      'due_at, created_at) VALUES (?, ?, ?, ?, ?, ?);',
      [
        target.partId,
        target.stageId,
        target.taskId,
        next,
        msOf(dueAt),
        nowMs(),
      ],
    );
    _syncDue(target);
    return next;
  });

  /// Corrects revision [revision] (e.g. the 1st deadline itself). Throws
  /// [StateError] when there is no such revision.
  void editDueRevision(DueTarget target, int revision, DateTime dueAt) =>
      transaction(() {
        holdBeforeDue(target);
        final (where, args) = dueWhere(target);
        db.execute(
          'UPDATE due_revisions SET due_at = ? WHERE $where AND revision = ?;',
          [msOf(dueAt), ...args, revision],
        );
        if (db.updatedRows == 0) {
          throw StateError('No revision $revision of this deadline.');
        }
        _syncDue(target);
      });

  /// Drops revision [revision]; later ones move down a number. Removing
  /// the only one removes the deadline.
  void removeDueRevision(DueTarget target, int revision) => transaction(() {
    holdBeforeDue(target);
    final (where, args) = dueWhere(target);
    db.execute('DELETE FROM due_revisions WHERE $where AND revision = ?;', [
      ...args,
      revision,
    ]);
    if (db.updatedRows == 0) {
      throw StateError('No revision $revision of this deadline.');
    }
    final later = [
      for (final r in db.select(
        'SELECT revision FROM due_revisions WHERE $where AND revision > ? '
        'ORDER BY revision;',
        [...args, revision],
      ))
        r['revision'] as int,
    ];
    for (final n in later) {
      db.execute(
        'UPDATE due_revisions SET revision = ? WHERE $where AND revision = ?;',
        [n - 1, ...args, n],
      );
    }
    _syncDue(target);
  });

  /// Sets the deadline in force: corrects the last revision, or makes the
  /// first when there is none.
  void _setCurrentDue(DueTarget target, DateTime dueAt) {
    final (where, args) = dueWhere(target);
    final last =
        db
                .select(
                  'SELECT MAX(revision) AS n FROM due_revisions WHERE $where;',
                  args,
                )
                .first['n']
            as int?;
    if (last == null) {
      extendDue(target, dueAt);
    } else {
      editDueRevision(target, last, dueAt);
    }
  }

  void _deleteRevisions(DueTarget target) {
    final (where, args) = dueWhere(target);
    db.execute('DELETE FROM due_revisions WHERE $where;', args);
  }

  /// Copies the last revision into the current-deadline column readers use.
  void _syncDue(DueTarget target) {
    final (where, args) = dueWhere(target);
    final rows = db.select(
      'SELECT due_at FROM due_revisions WHERE $where '
      'ORDER BY revision DESC LIMIT 1;',
      args,
    );
    final due = rows.isEmpty ? null : rows.first['due_at'] as int;
    if (target.taskId != null) {
      db.execute('UPDATE tasks SET due_at = ? WHERE id = ?;', [
        due,
        target.taskId,
      ]);
    } else if (due == null) {
      db.execute(
        'DELETE FROM part_stage_dues WHERE part_id = ? AND stage_id = ?;',
        [target.partId, target.stageId],
      );
    } else {
      db.execute(
        'INSERT INTO part_stage_dues (part_id, stage_id, due_at) '
        'VALUES (?, ?, ?) ON CONFLICT (part_id, stage_id) '
        'DO UPDATE SET due_at = excluded.due_at;',
        [target.partId, target.stageId, due],
      );
    }
  }

  /// Sets or clears (null) when production work began for a part × stage.
  void setPartKickoff(int partId, int stageId, DateTime? kickoffAt) =>
      transaction(() => _setPartKickoff(partId, stageId, kickoffAt));

  void _setPartKickoff(int partId, int stageId, DateTime? kickoffAt) {
    holdBeforeDates(worksOfStage, [stageId]);
    if (kickoffAt == null) {
      db.execute(
        'DELETE FROM part_stage_kickoffs WHERE part_id = ? AND stage_id = ?;',
        [partId, stageId],
      );
      return;
    }
    db.execute(
      'INSERT INTO part_stage_kickoffs (part_id, stage_id, kickoff_at) '
      'VALUES (?, ?, ?) ON CONFLICT (part_id, stage_id) '
      'DO UPDATE SET kickoff_at = excluded.kickoff_at;',
      [partId, stageId, msOrNull(kickoffAt)],
    );
  }

  /// Sets or clears one task's own kickoff (a cut's override).
  void setTaskKickoff(int taskId, DateTime? kickoffAt) => transaction(() {
    holdBeforeDates(worksOfTask, [taskId]);
    db.execute('UPDATE tasks SET kickoff_at = ? WHERE id = ?;', [
      msOrNull(kickoffAt),
      taskId,
    ]);
  });

  /// Writes a part × stage's production schedule — kickoff and deadline —
  /// in one transaction, as a timeline bar dropped after a drag. A null
  /// clears that end.
  void setPartSchedule(
    int partId,
    int stageId, {
    required DateTime? kickoffAt,
    required DateTime? dueAt,
  }) => transaction(() {
    if (kickoffAt != null && dueAt != null && dueAt.isBefore(kickoffAt)) {
      throw ArgumentError('A deadline cannot come before the kickoff.');
    }
    setPartKickoff(partId, stageId, kickoffAt);
    if (dueAt == null) {
      clearPartDue(partId, stageId);
    } else {
      setPartDue(partId, stageId, dueAt);
    }
  });

  /// A new task's production kickoff defaults to the day it was entered:
  /// on its part × stage when the cut is in a part (unless the part
  /// already has one), else on the task itself.
  void defaultKickoff(int taskId) {
    final day = dayRange(clock(), settings.dayStartMinutes).start;
    final at = msOf(DateTime(day.year, day.month, day.day));
    db
      ..execute(
        '''
INSERT OR IGNORE INTO part_stage_kickoffs (part_id, stage_id, kickoff_at)
SELECT c.part_id, t.stage_id, ? FROM tasks t JOIN cuts c ON c.id = t.cut_id
WHERE t.id = ? AND c.part_id IS NOT NULL;''',
        [at, taskId],
      )
      ..execute(
        '''
UPDATE tasks SET kickoff_at = ? WHERE id = ? AND kickoff_at IS NULL
  AND NOT EXISTS (SELECT 1 FROM cuts c WHERE c.id = tasks.cut_id
                  AND c.part_id IS NOT NULL);''',
        [at, taskId],
      );
  }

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

  /// Sets [status]. `submitted_at` is when the cut was FIRST handed in —
  /// finished and counted once by pace, totals and statistics
  /// (2026-11-28 유저: 완료와 제출 합침); handing in a retake stamps that
  /// take's row instead.
  ///
  /// A shared (겸용) cut is one cut in progress (유저 2026-11-28): the
  /// status goes to the same stage's task of every live cut in its group.
  void setStatus(int taskId, TaskStatus status) => transaction(() {
    _sharedSiblings(taskId).forEach((id) => _setOneStatus(id, status));
    _setOneStatus(taskId, status);
  });

  /// Moves every task in [taskIds] to [status] in one transaction, with
  /// the same timestamps a single [setStatus] would set.
  void setStatusMany(Iterable<int> taskIds, TaskStatus status) =>
      transaction(() {
        for (final id in taskIds) {
          setStatus(id, status);
        }
      });

  void _setOneStatus(int taskId, TaskStatus status) {
    final now = nowMs();
    final submitted = status == TaskStatus.submitted ? 1 : 0;
    transaction(() {
      if (submitted == 1) {
        // Out of hand: a timer running on it pauses.
        db.execute(
          'UPDATE work_intervals SET stopped_at = MAX(?, started_at) '
          'WHERE stopped_at IS NULL AND task_id = ?;',
          [now, taskId],
        );
        db.execute(
          '''
UPDATE retakes SET submitted_at = ?
WHERE task_id = ? AND submitted_at IS NULL
  AND take = (SELECT MAX(take) FROM retakes WHERE task_id = ?);''',
          [now, taskId, taskId],
        );
      }
      if (submitted == 1) {
        db.execute(
          '''
UPDATE tasks SET submitted_due_at =
  (SELECT due_at FROM task_dues WHERE task_id = tasks.id)
WHERE id = ? AND submitted_at IS NULL;''',
          [taskId],
        );
      }
      db.execute(
        'UPDATE tasks SET status = ?, '
        'submitted_at = CASE WHEN ? THEN COALESCE(submitted_at, ?) '
        'ELSE submitted_at END '
        'WHERE id = ?;',
        [status.dbName, submitted, now, taskId],
      );
    });
  }

  /// Corrects when [taskId] was handed in (유저 2026-12-13): [take] 1
  /// the first hand-in (`submitted_at`, what pace and statistics count),
  /// n retake n's. Moved to the working day [day], its time of day kept
  /// ([movedToWorkDay]). A shared (겸용) cut moves whole, as [setStatus]
  /// does; a take not handed in is left alone.
  void setHandedInDay(int taskId, DateTime day, {int take = 1}) =>
      transaction(() {
        for (final id in [taskId, ..._sharedSiblings(taskId)]) {
          _setOneHandedIn(id, day, take);
        }
      });

  void _setOneHandedIn(int taskId, DateTime day, int take) {
    final (table, where, args) = take == 1
        ? ('tasks', 'id = ?', [taskId])
        : ('retakes', 'task_id = ? AND take = ?', [taskId, take]);
    final rows = db.select(
      'SELECT submitted_at FROM $table WHERE $where;',
      args,
    );
    final was = rows.isEmpty ? null : utcOrNull(rows.first['submitted_at']);
    if (was == null) return;
    final at = movedToWorkDay(was, day, settings.dayStartMinutes);
    db.execute('UPDATE $table SET submitted_at = ? WHERE $where;', [
      msOf(at),
      ...args,
    ]);
  }

  /// Records the next take (2, 3, …) and moves the task to retake.
  ///
  /// A shared (겸용) cut is retaken whole (유저 2026-11-28): every live cut
  /// of its group gets the stage's next take too.
  int requestRetake(int taskId, {DateTime? dueAt}) => transaction(() {
    for (final other in _sharedSiblings(taskId)) {
      _retakeOne(other, dueAt);
    }
    return _retakeOne(taskId, dueAt);
  });

  int _retakeOne(int taskId, DateTime? dueAt) {
    final take =
        db.select(
              'SELECT COALESCE(MAX(take), 1) + 1 AS t FROM retakes '
              'WHERE task_id = ?;',
              [taskId],
            ).first['t']
            as int;
    db
      ..execute(
        'INSERT INTO retakes (task_id, take, received_at, due_at) '
        'VALUES (?, ?, ?, ?);',
        [taskId, take, nowMs(), msOrNull(dueAt)],
      )
      ..execute("UPDATE tasks SET status = 'retake' WHERE id = ?;", [taskId]);
    return take;
  }

  /// The same stage's live tasks on the other live cuts of [taskId]'s
  /// shared (겸용) group; empty for a cut in no group.
  List<int> _sharedSiblings(int taskId) => [
    for (final r in db.select(
      '''
SELECT t2.id FROM tasks t JOIN cuts c ON c.id = t.cut_id
-- live_tasks leaves out the tasks of archived cuts.
JOIN cuts c2
  ON COALESCE(c2.shared_with, c2.id) = COALESCE(c.shared_with, c.id)
JOIN live_tasks t2 ON t2.cut_id = c2.id AND t2.stage_id = t.stage_id
WHERE t.id = ?1 AND t2.id <> ?1;''',
      [taskId],
    ))
      r['id'] as int,
  ];

  /// Adds a task for one stage of a cut or an item (exactly one).
  int addTask(int stageId, {int? cutId, int? itemId, DateTime? dueAt}) {
    db.execute(
      'INSERT INTO tasks (stage_id, cut_id, item_id, received_at, due_at) '
      'VALUES (?, ?, ?, ?, ?);',
      [stageId, cutId, itemId, nowMs(), msOrNull(dueAt)],
    );
    final id = db.lastInsertRowId;
    if (dueAt != null) {
      db.execute(
        'INSERT INTO due_revisions (task_id, revision, due_at, created_at) '
        'VALUES (?, 1, ?, ?);',
        [id, msOf(dueAt), nowMs()],
      );
    }
    defaultKickoff(id);
    return id;
  }

  /// Creates a task for [stageId] on every live cut of the part that does
  /// not have one yet, and returns the new task ids.
  List<int> addTasksForPart(int partId, int stageId) => transaction(() {
    final cuts = db.select(
      'SELECT c.id FROM cuts c WHERE c.part_id = ? AND c.archived_at IS NULL '
      'AND NOT EXISTS (SELECT 1 FROM tasks t WHERE t.cut_id = c.id '
      'AND t.stage_id = ? AND t.archived_at IS NULL) ORDER BY c.sort_key, c.id;',
      [partId, stageId],
    );
    if (cuts.isEmpty) return const <int>[];
    // One statement for all cuts; then the part's default kickoff once.
    final now = nowMs();
    final insert = db.prepare(
      'INSERT INTO tasks (stage_id, cut_id, received_at) VALUES (?, ?, ?);',
    );
    final ids = <int>[];
    try {
      for (final c in cuts) {
        insert.execute([stageId, c['id'], now]);
        ids.add(db.lastInsertRowId);
      }
    } finally {
      insert.close();
    }
    defaultKickoff(ids.first);
    return ids;
  });

  /// Registers work by stage — the checkboxes on the registration
  /// screen: each of [stageIds] gets a task on every cut of [partId], or
  /// on each of [cutIds] for cuts outside a part. Cut × stage pairs that
  /// already have a task are skipped. Returns the new task ids.
  List<int> addTasksForStages(
    List<int> stageIds, {
    int? partId,
    List<int> cutIds = const [],
  }) => transaction(() {
    final created = <int>[];
    for (final stage in stageIds) {
      if (partId != null) created.addAll(addTasksForPart(partId, stage));
      for (final cut in cutIds) {
        final has = db.select(
          'SELECT 1 FROM tasks WHERE cut_id = ? AND stage_id = ? '
          'AND archived_at IS NULL;',
          [cut, stage],
        );
        if (has.isEmpty) created.add(addTask(stage, cutId: cut));
      }
    }
    return created;
  });

  /// The work's stage ids for a role — the shortcut that ticks the
  /// role's checkboxes. A stage name the work lacks is added at the end
  /// of its list.
  List<int> roleStageIds(int roleId, int workId) => transaction(() {
    final names = [
      for (final r in db.select(
        'SELECT stage_name FROM role_stages WHERE role_id = ? ORDER BY position;',
        [roleId],
      ))
        r['stage_name'] as String,
    ];
    return [
      for (final name in names)
        stages(workId).where((s) => s.name == name).firstOrNull?.id ??
            addStage(workId, name),
    ];
  });

  /// Registers work by role: [roleStageIds] then [addTasksForStages].
  List<int> applyRole(
    int roleId, {
    required int workId,
    int? partId,
    List<int> cutIds = const [],
  }) => transaction(
    () => addTasksForStages(
      roleStageIds(roleId, workId),
      partId: partId,
      cutIds: cutIds,
    ),
  );

  /// A task's memo (유저 2026-11-29: written as items are registered);
  /// blank or null clears it.
  void setTaskNote(int taskId, String? note) => db.execute(
    'UPDATE tasks SET note = ? WHERE id = ?;',
    [textOrNull(note), taskId],
  );

  /// Runs [body] — several writes of one user action — as one: all of it
  /// or, when it throws, none; and one step of the undo history. Nested
  /// batches join the outermost.
  T batch<T>(T Function() body) => transaction(body);

  @protected
  T transaction<T>(T Function() body) {
    db.execute('SAVEPOINT catalogue;');
    _depth++;
    try {
      final result = body();
      if (_depth == 1) _settleAfterDates();
      db.execute('RELEASE catalogue;');
      return result;
    } catch (_) {
      db.execute('ROLLBACK TO catalogue;');
      db.execute('RELEASE catalogue;');
      rethrow;
    } finally {
      if (--_depth == 0) {
        _placesHeld = false;
        _barsBefore = null;
        _dateWorks = {};
      }
    }
  }

  int _depth = 0;
  bool _placesHeld = false;

  /// Puts a part × stage on hold ([waiting]) or takes it off; [reason]
  /// and [until] (expected) are optional. Cuts with their own setting keep
  /// it (see [setTaskWaiting], [followPartWaiting]).
  void setPartWaiting(
    int partId,
    int stageId, {
    required bool waiting,
    String? reason,
    DateTime? until,
  }) {
    if (!waiting) {
      db.execute(
        'DELETE FROM part_stage_waits WHERE part_id = ? AND stage_id = ?;',
        [partId, stageId],
      );
      return;
    }
    db.execute(
      'INSERT INTO part_stage_waits (part_id, stage_id, reason, until_at, '
      'since_at) VALUES (?, ?, ?, ?, ?) ON CONFLICT (part_id, stage_id) '
      'DO UPDATE SET reason = excluded.reason, until_at = excluded.until_at;',
      [partId, stageId, textOrNull(reason), msOrNull(until), nowMs()],
    );
  }

  /// One task's own waiting setting, overriding its part × stage.
  void setTaskWaiting(
    int taskId, {
    required bool waiting,
    String? reason,
    DateTime? until,
  }) =>
      setWaitingMany([taskId], waiting: waiting, reason: reason, until: until);

  /// [setTaskWaiting] for many tasks in one transaction.
  void setWaitingMany(
    Iterable<int> taskIds, {
    required bool waiting,
    String? reason,
    DateTime? until,
  }) => transaction(() {
    final now = nowMs();
    final stmt = db.prepare(
      'UPDATE tasks SET wait_state = ?, wait_reason = ?, wait_until = ?, '
      'wait_since = CASE WHEN ? = 1 THEN COALESCE(wait_since, ?) END '
      'WHERE id = ?;',
    );
    try {
      for (final id in taskIds) {
        final state = waiting ? 1 : 0;
        final why = waiting ? textOrNull(reason) : null;
        final expected = waiting ? msOrNull(until) : null;
        stmt.execute([state, why, expected, state, now, id]);
      }
    } finally {
      stmt.close();
    }
  });

  /// Drops the tasks' own waiting setting: they follow their part × stage.
  void followPartWaiting(Iterable<int> taskIds) => transaction(() {
    for (final id in taskIds) {
      db.execute(
        'UPDATE tasks SET wait_state = NULL, wait_reason = NULL, '
        'wait_until = NULL, wait_since = NULL WHERE id = ?;',
        [id],
      );
    }
  });

  /// Takes [taskIds] off the user's hands — someone else does them now.
  /// They leave the lists, the cuts in hand, the pace and the calendar;
  /// their timer time stays in the statistics. [note] is optional.
  void handOff(Iterable<int> taskIds, {String? note}) => transaction(() {
    final now = nowMs();
    for (final id in taskIds) {
      db.execute(
        'UPDATE tasks SET handed_off_at = COALESCE(handed_off_at, ?), '
        'handed_off_note = ? WHERE id = ?;',
        [now, textOrNull(note), id],
      );
    }
  });

  /// [handOff] for every live task of a part × stage. Answers their ids.
  List<int> handOffPart(int partId, int stageId, {String? note}) =>
      transaction(() {
        final ids = [
          for (final r in db.select(
            'SELECT t.id FROM live_tasks t JOIN cuts c ON c.id = t.cut_id '
            'WHERE c.part_id = ? AND t.stage_id = ?;',
            [partId, stageId],
          ))
            r['id'] as int,
        ];
        handOff(ids, note: note);
        return ids;
      });

  /// Brings handed-off tasks back.
  void undoHandOff(Iterable<int> taskIds) => transaction(() {
    for (final id in taskIds) {
      db.execute(
        'UPDATE tasks SET handed_off_at = NULL, handed_off_note = NULL '
        'WHERE id = ?;',
        [id],
      );
    }
  });

  /// Creates a work whose editable stage list is a copy of [presetId]
  /// (the default preset when null). Later preset edits do not touch it.
  int createWork(String title, {int? clientId, int? presetId, int? color}) =>
      transaction(() {
        db.execute(
          'INSERT INTO works (client_id, title, color, created_at) '
          'VALUES (?, ?, ?, ?);',
          [clientId, title, _opaque(color), nowMs()],
        );
        final workId = db.lastInsertRowId;
        db.execute(
          'INSERT INTO work_stages (work_id, name, position) '
          'SELECT ?, name, position FROM stage_preset_items '
          'WHERE preset_id = ? ORDER BY position;',
          [workId, presetId ?? defaultPresetId()],
        );
        for (final s in stages(workId)) {
          if (defaultStageKind(s.name) == StageKind.item) {
            setStageKind(s.id, StageKind.item);
          }
        }
        return workId;
      });

  void renameWork(int workId, String title) =>
      db.execute('UPDATE works SET title = ? WHERE id = ?;', [title, workId]);

  void setWorkClient(int workId, int? clientId) => db.execute(
    'UPDATE works SET client_id = ? WHERE id = ?;',
    [clientId, workId],
  );

  /// Sets a work's own colour (유저 2026-11-30) — any opaque ARGB; null
  /// clears it, and the work shows its client's colour again.
  void setWorkColor(int workId, int? color) => db.execute(
    'UPDATE works SET color = ? WHERE id = ?;',
    [_opaque(color), workId],
  );

  void setWorkUsesScenes(int workId, bool on) => db.execute(
    'UPDATE works SET scenes = ? WHERE id = ?;',
    [if (on) 1 else 0, workId],
  );

  /// Adds a client.
  int addClient(String name, {int? color}) {
    db.execute('INSERT INTO clients (name, color) VALUES (?, ?);', [
      name,
      _opaque(color),
    ]);
    return db.lastInsertRowId;
  }

  void renameClient(int clientId, String name) =>
      db.execute('UPDATE clients SET name = ? WHERE id = ?;', [name, clientId]);

  /// Sets a client's colour (any opaque ARGB); null goes back to the
  /// default grey.
  void setClientColor(int clientId, int? color) => db.execute(
    'UPDATE clients SET color = ? WHERE id = ?;',
    [_opaque(color), clientId],
  );

  /// [color] when it is an opaque 32-bit ARGB (or null); throws otherwise.
  /// The one rule for every stored colour (works and clients).
  static int? _opaque(int? color) {
    if (color != null && (color < 0xFF000000 || color > 0xFFFFFFFF)) {
      throw ArgumentError.value(color, 'color', 'not an opaque ARGB');
    }
    return color;
  }

  int addEpisode(int workId, String number, {String? title}) {
    final v = _episodeKey(number);
    db.execute(
      'INSERT INTO episodes (work_id, number, sort_key, title) '
      'VALUES (?, ?, ?, ?);',
      [workId, v, naturalSortKey(v), title],
    );
    return db.lastInsertRowId;
  }

  /// Renames an episode (its number keeps sorting naturally) and sets or
  /// clears its title.
  void renameEpisode(int episodeId, String number, {String? title}) {
    final v = _episodeKey(number);
    db.execute(
      'UPDATE episodes SET number = ?, sort_key = ?, title = ? WHERE id = ?;',
      [v, naturalSortKey(v), title, episodeId],
    );
  }

  /// The stored value of an episode number the user typed.
  String _episodeKey(String typed) =>
      storedNumber(typed, settings.episodeStyle);

  /// Adds a part (a bundle of the user's cuts) to an episode. The cut
  /// count may be known before the cuts themselves.
  int addPart(int episodeId, String label, {int? plannedCutCount}) {
    db.execute(
      'INSERT INTO parts (episode_id, label, sort_key, planned_cut_count) '
      'VALUES (?, ?, ?, ?);',
      [episodeId, label, naturalSortKey(label), plannedCutCount],
    );
    return db.lastInsertRowId;
  }

  void renamePart(int partId, String label) => db.execute(
    'UPDATE parts SET label = ?, sort_key = ? WHERE id = ?;',
    [label, naturalSortKey(label), partId],
  );

  /// Sets or clears how many cuts the part is expected to have.
  void setPlannedCutCount(int partId, int? count) => db.execute(
    'UPDATE parts SET planned_cut_count = ? WHERE id = ?;',
    [count, partId],
  );
}
