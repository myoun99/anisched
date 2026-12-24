import 'package:sqlite3/common.dart';

import '../../../models/catalogue.dart';
import '../../../models/cut_numbers.dart';
import '../../../models/number_style.dart';
import '../reads/cut_reads.dart';
import 'archive_writes.dart';
import 'transactions.dart';
import 'work_writes.dart';

/// Cuts and named items: added, numbered, shared (겸용), taken out.
mixin CutWrites on Transactions, CutReads, WorkWrites, ArchiveWrites {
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
}
