import 'dart:convert';
import 'dart:math';

import 'package:sqlite3/common.dart';

import 'catalogue_store.dart';
import 'document_rows.dart';
import 'document_shape.dart';
import 'row_changes.dart';
import 'undo_history.dart';
import 'work_timer.dart';

/// What a merge did: changes written again, changes the other copy's later
/// edit won over (or a delete it kept from happening), rows brought back
/// so nothing points at nothing, and new rows given another id.
typedef MergeOutcome = ({int replayed, int kept, int revived, int renumbered});

/// Merges this device's unsaved changes onto another device's copy of the
/// document (유저 2026-12-02: several devices, nothing lost): the rows
/// become [remotePath]'s (a prepared document), then the change log's
/// changes are written again on top — the log is afterwards what this
/// device adds to them ([UndoHistory.rebase]). [localPath] is this
/// device's rows as they were before (its snapshot), to bring back a row
/// the other copy deleted that something here still points at.
///
/// Per row and column, against the rows as this device last had them
/// (the first image of each row in the log):
/// - a column changed here and not there takes this device's value; one
///   changed on both takes the later change's (the log's time against the
///   row's `changed_at`);
/// - a row changed here that the other copy deleted comes back;
/// - a row deleted here that the other copy changed stays;
/// - a row made here whose id the other copy used for another gets a new
///   id, and every reference to it follows — foreign keys and the ids in
///   text ([textColumns]);
/// - a row made here that one of the document's unique keys says is a row
///   there already (the same cut number in an episode, a stage's task on a
///   cut, a retake's take, a stage name in a work: [appKeys]) is that row;
/// - one default stage preset: the later choice; one deadline revision
///   number of a task made on both: one revision, the later value;
/// - time: a stretch that runs into another's later start is cut there
///   ([WorkTimerStore.settleOverlaps]) — the later timer wins;
/// Lanes are then settled by the one rule ([CatalogueStore.settleLanes]).
/// All of it in one savepoint: a failure changes nothing.
MergeOutcome rebaseOnto(
  CommonDatabase db, {
  required String remotePath,
  required String localPath,
}) {
  final log = UndoHistory.of(db);
  if (log == null) throw StateError('No change log to merge from.');
  final schema = readShape(db);
  final entities = rowChanges(log.unsynced(), schema);
  db
    ..execute('ATTACH DATABASE ? AS theirs', [remotePath])
    ..execute('ATTACH DATABASE ? AS mine', [localPath]);
  try {
    expectSameTables(db, 'theirs', remotePath);
    final replay = _Replay(db, log, schema, entities);
    return log.rebase(
      replaceRows: () => replaceRowsFrom(db, 'theirs'),
      replay: replay.run,
    );
  } finally {
    db
      ..execute('DETACH DATABASE theirs')
      ..execute('DETACH DATABASE mine');
  }
}

/// Unique indexes that choose one row rather than name one thing, and the
/// flag they hold: the later choice keeps it.
const _choiceIndexes = {'stage_presets_one_default': 'is_default'};

/// Every text column of the document, and whether ids live in it (a
/// card's key: `part:<part>:<stage>`, `items:<episode>:<stage>`, …). A new
/// text column must be named here (a test reads the schema).
const textColumns = <String, bool>{
  'clients.name': false,
  'cuts.note': false,
  'cuts.number': false,
  'cuts.scene': false,
  'cuts.sort_key': false,
  'devices.id': false,
  'devices.name': false,
  'devices.platform': false,
  'episodes.number': false,
  'episodes.sort_key': false,
  'episodes.title': false,
  'events.day': false,
  'events.note': false,
  'events.title': false,
  'group_order.group_key': true,
  'items.label': false,
  'items.sort_key': false,
  'lane_pins.group_key': true,
  'part_stage_waits.reason': false,
  'parts.label': false,
  'parts.note': false,
  'parts.sort_key': false,
  'retakes.note': false,
  'role_stages.stage_name': false,
  'roles.name': false,
  'roles.seed_key': false,
  'settings.key': false,
  // The timer's target (a task id) is a choice of this device, never
  // logged; the rest are numbers, names and switches.
  'settings.value': false,
  'stage_preset_items.name': false,
  'stage_presets.name': false,
  'stage_presets.seed_key': false,
  'tasks.handed_off_note': false,
  'tasks.note': false,
  'tasks.status': false,
  'tasks.wait_reason': false,
  'work_stages.kind': false,
  'work_stages.name': false,
  'works.title': false,
};

/// Tables whose rows put no bar anywhere, and columns that say nothing of
/// one: changes to just these leave every bar where it is. (A bar is a
/// plan span; the production dates and holds draw none.)
const _offBoardTables = {
  'clients',
  'devices',
  'events',
  'due_revisions',
  'group_order',
  'lane_pins',
  'part_stage_dues',
  'part_stage_kickoffs',
  'part_stage_waits',
  'role_stages',
  'roles',
  'stage_preset_items',
  'stage_presets',
  'work_intervals',
};
const _offBoardColumns = {
  'color',
  'due_at',
  'handed_off_note',
  'kickoff_at',
  'label',
  'name',
  'note',
  'title',
  'wait_reason',
};

bool _movesBars(RowChange e) =>
    !_offBoardTables.contains(e.table.name) &&
    (e.isNew ||
        e.last == null ||
        !e.times.keys.every(_offBoardColumns.contains));

/// The tables of the ids in a card's key, by its kind.
const _keyIds = {
  'part': ['parts', 'work_stages'],
  'nopart': ['episodes', 'work_stages'],
  'items': ['episodes', 'work_stages'],
  'span': ['plan_spans'],
};

// ---- writing them again ----

typedef _Found = ({int rowid, RowImage row});

class _Replay {
  _Replay(this.db, this.log, this.schema, this.entities);

  final CommonDatabase db;
  final UndoHistory log;
  final Map<String, TableShape> schema;
  final List<RowChange> entities;

  /// This device's id of a row it made → the id it has now.
  final ids = <String, Map<Object?, Object?>>{};

  /// Rows deleted here, as they were: brought back when the other copy
  /// put something under them.
  final gone = <String, Map<Object?, RowImage>>{};

  /// The highest id handed out per table so far.
  final _top = <String, int>{};

  int replayed = 0;
  int kept = 0;
  int revived = 0;
  int renumbered = 0;

  MergeOutcome run() {
    for (final e in entities) {
      if (e.isNew && e.last != null) _insert(e);
    }
    for (final e in entities) {
      if (!e.isNew && e.last != null) _update(e);
    }
    for (final e in [...entities]..sort((a, b) => a.lastSeq - b.lastSeq)) {
      if (!e.isNew && e.last == null) _delete(e);
    }
    _repair();
    // One stretch of time at a time: the later start wins.
    if (entities.any((e) => e.table.name == 'work_intervals')) {
      WorkTimerStore(db).settleOverlaps();
    }
    // Bars only move where this device's changes reach them (the other
    // copy's bars are settled already): reading every bar is the slow
    // part of a merge, so only then.
    if (entities.any(_movesBars)) CatalogueStore(db).settleLanes();
    return (
      replayed: replayed,
      kept: kept,
      revived: revived,
      renumbered: renumbered,
    );
  }

  /// [image] with this device's ids turned into the merged ones.
  RowImage _mapped(TableShape t, RowImage image) {
    final out = {...image};
    for (final MapEntry(key: col, value: parent) in t.fks.entries) {
      final v = out[col];
      if (v != null) out[col] = ids[parent]?[v] ?? v;
    }
    for (final col in t.cols) {
      if (textColumns['${t.name}.$col'] == true && out[col] is String) {
        out[col] = _cardKey(out[col]! as String);
      }
    }
    return out;
  }

  String _cardKey(String key) {
    final parts = key.split(':');
    final tables = _keyIds[parts.first];
    if (tables == null || parts.length != tables.length + 1) return key;
    return [
      parts.first,
      for (final (i, table) in tables.indexed)
        switch (int.tryParse(parts[i + 1])) {
          final id? => '${ids[table]?[id] ?? id}',
          null => parts[i + 1],
        },
    ].join(':');
  }

  String _json(TableShape t) =>
      'json_object(${t.cols.map((c) => "'$c', \"$c\"").join(', ')})';

  _Found? _find(TableShape t, String where, List<Object?> args) {
    final r = db
        .select(
          'SELECT rowid AS r, ${_json(t)} AS j FROM main."${t.name}" '
          'WHERE $where LIMIT 1;',
          args,
        )
        .firstOrNull;
    return r == null ? null : (rowid: r['r'] as int, row: imageOf(r['j'])!);
  }

  _Found? _byKey(TableShape t, RowImage image) => _find(
    t,
    t.key.map((c) => '"$c" IS ?').join(' AND '),
    [for (final c in t.key) image[c]],
  );

  /// [exprs] worked out over [image]'s columns.
  List<Object?> _over(TableShape t, RowImage image, List<String> exprs) => db
      .select(
        'SELECT ${exprs.map((e) => '($e)').join(', ')} FROM (SELECT '
        '${t.cols.map((c) => '${_value(c)} AS "$c"').join(', ')});',
        [jsonEncode(image)],
      )
      .first
      .values;

  /// Whether [image] meets a partial index's condition.
  bool _meets(TableShape t, RowImage image, String? where) =>
      where == null ||
      db.select(
        'SELECT 1 FROM (SELECT ${t.cols.map((c) => 'json_extract(?1, \'\$."$c"\') AS "$c"').join(', ')}) '
        'WHERE $where;',
        [jsonEncode(image)],
      ).isNotEmpty;

  /// The row there already that [image] is, by one of the unique keys.
  _Found? _sameRow(TableShape t, RowImage image) {
    if (!t.byId) {
      final row = _byKey(t, image);
      if (row != null) return row;
    }
    for (final u in t.uniques) {
      if (_choiceIndexes.containsKey(u.name)) continue;
      final keys = _over(t, image, u.cols);
      if (keys.contains(null)) continue; // NULLs are never the same key
      if (!_meets(t, image, u.where)) continue;
      final row = _find(
        t,
        [
          for (final c in u.cols) '($c) IS ?',
          if (u.where != null) '(${u.where})',
        ].join(' AND '),
        keys,
      );
      if (row != null) return row;
    }
    return null;
  }

  /// Runs [sql] with [values] as JSON (`?1`) and [rowid] (`?2`), logged
  /// at [at] — this device's time of the change; null: now.
  void _write(int? at, String sql, Map<String, Object?> values, [int? rowid]) {
    final args = [jsonEncode(values), ?rowid];
    if (at == null) {
      db.execute(sql, args);
    } else {
      log.stampedAt(at, () => db.execute(sql, args));
    }
  }

  String _value(String c) => 'json_extract(?1, \'\$."$c"\')';

  void _insertRow(TableShape t, RowImage image, int? at) {
    _choose(t, image, at);
    _write(
      at,
      'INSERT INTO main."${t.name}" (${t.data.map((c) => '"$c"').join(', ')}) '
      'VALUES (${t.data.map(_value).join(', ')});',
      {for (final c in t.data) c: image[c]},
    );
  }

  /// A one-of-a-kind flag ([_choiceIndexes]) both copies set: the later.
  void _choose(TableShape t, RowImage image, int? at) {
    for (final u in t.uniques) {
      if (!_choiceIndexes.containsKey(u.name) || !_meets(t, image, u.where)) {
        continue;
      }
      final other = _find(t, '(${u.where ?? '1'})', const []);
      if (other == null || (t.byId && other.row['id'] == image['id'])) {
        continue;
      }
      final theirs = other.row[changedAtColumn] as int? ?? 0;
      if ((at ?? theirs) >= theirs) {
        // Theirs gives way.
        final flag = _choiceIndexes[u.name]!;
        _write(
          at,
          'UPDATE main."${t.name}" SET "$flag" = 0 '
          'WHERE rowid = ?2;',
          const {},
          other.rowid,
        );
      } else {
        image[_choiceIndexes[u.name]!] = 0;
        kept++;
      }
    }
  }

  int _nextId(TableShape t) {
    final there =
        db
                .select(
                  'SELECT COALESCE(MAX(id), 0) AS n FROM main."${t.name}";',
                )
                .first['n']
            as int;
    final here = entities
        .where((e) => e.table == t && e.isNew)
        .map((e) => e.last?['id'])
        .whereType<int>()
        .fold(0, max);
    final next = [there, here, _top[t.name] ?? 0].reduce(max) + 1;
    _top[t.name] = next;
    return next;
  }

  void _insert(RowChange e) {
    final t = e.table;
    final image = _mapped(t, e.last!);
    final same = _sameRow(t, image);
    if (same != null) {
      if (t.byId) (ids[t.name] ??= {})[e.last!['id']] = same.row['id'];
      _cells(t, same, image, e.times, null);
      return;
    }
    if (t.byId && _byKey(t, image) != null) {
      final fresh = _nextId(t);
      (ids[t.name] ??= {})[e.last!['id']] = fresh;
      image['id'] = fresh;
      renumbered++;
    }
    _insertRow(t, image, e.at);
    replayed++;
  }

  void _update(RowChange e) {
    final t = e.table;
    final base = _mapped(t, e.base!);
    final image = _mapped(t, e.last!);
    final there = _byKey(t, base);
    if (there == null) {
      // Deleted there, changed here: it comes back.
      final same = _sameRow(t, image);
      if (same != null) {
        _cells(t, same, image, e.times, null);
      } else {
        _insertRow(t, image, e.at);
        revived++;
      }
      return;
    }
    _cells(t, there, image, e.times, base);
  }

  /// Writes [mine]'s columns over [there]'s: those changed here (all,
  /// for a row made on both — [base] null) unless the other copy changed
  /// them later.
  void _cells(
    TableShape t,
    _Found there,
    RowImage mine,
    Map<String, int> times,
    RowImage? base,
  ) {
    final theirs = there.row;
    final theirTime = theirs[changedAtColumn] as int? ?? 0;
    final set = <String, Object?>{};
    var at = 0;
    for (final c in t.data) {
      if (t.byId && c == 'id') continue;
      final ours = times[c];
      if (ours == null || mine[c] == theirs[c]) continue;
      if ((base != null && theirs[c] == base[c]) || ours >= theirTime) {
        set[c] = mine[c];
        at = max(at, ours);
      } else {
        kept++;
      }
    }
    if (set.isEmpty) return;
    try {
      _write(
        at,
        'UPDATE main."${t.name}" SET '
        '${set.keys.map((c) => '"$c" = ${_value(c)}').join(', ')} '
        'WHERE rowid = ?2;',
        set,
        there.rowid,
      );
      replayed++;
    } on SqliteException {
      // A unique key the other copy holds now: theirs stays.
      kept++;
    }
  }

  void _delete(RowChange e) {
    final t = e.table;
    final base = _mapped(t, e.base!);
    final there = _byKey(t, base);
    if (there == null) return;
    if (!sameData(t, there.row, base)) {
      kept++; // changed there: kept
      return;
    }
    if (t.byId) (gone[t.name] ??= {})[base['id']] = base;
    _write(
      e.deletedAt,
      'DELETE FROM main."${t.name}" WHERE rowid = ?2;',
      const {},
      there.rowid,
    );
    replayed++;
  }

  /// Brings back the rows something points at that are gone: as this
  /// device had them, or as it deleted them.
  void _repair() {
    while (true) {
      final missing = <(String, Object?)>{};
      for (final v in db.select('PRAGMA main.foreign_key_check;')) {
        final child = v['table'] as String;
        final fk =
            db.select(
                  'SELECT "from" FROM pragma_foreign_key_list(?) '
                  'WHERE id = ?;',
                  [child, v['fkid']],
                ).first['from']
                as String;
        final value = db.select(
          'SELECT "$fk" AS v FROM main."$child" WHERE rowid = ?;',
          [v['rowid']],
        ).first['v'];
        if (value != null) missing.add((v['parent'] as String, value));
      }
      if (missing.isEmpty) return;
      var progress = false;
      for (final (table, id) in missing) {
        final t = schema[table]!;
        final back =
            imageOf(
              db.select(
                'SELECT ${_json(t)} AS j FROM mine."$table" WHERE id = ?;',
                [id],
              ).firstOrNull?['j'],
            ) ??
            gone[table]?[id];
        if (back == null) continue;
        _insertRow(t, back, null);
        revived++;
        progress = true;
      }
      if (!progress) {
        throw StateError(
          'A merge would leave rows pointing at nothing: '
          '${missing.map((m) => '${m.$1} ${m.$2}').join(', ')}',
        );
      }
    }
  }
}
