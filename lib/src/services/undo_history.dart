import 'dart:async';
import 'dart:math';

import 'package:sqlite3/common.dart';

import '../core/clock.dart';
import '../models/document.dart';
import 'document_rows.dart';

/// Undo and redo for every write to the document (유저 2026-11-28), from
/// this device's change log.
///
/// Triggers kept in the connection's temp schema write, for each row a
/// write touches, a row of `local_changes`: the table, what happened
/// (`i`nsert, `u`pdate, `d`elete), the row's id before and after, its
/// columns before and after as JSON, and when (sqlite.org, "Automatic
/// Undo/Redo Using SQLite", with the row's images in place of SQL text).
/// Plain SQL, so it runs the same on the device's SQLite and in the
/// browser's WebAssembly one, where the session extension is not built
/// in. The log is one of this device's own tables ([localTablePrefix]):
/// in the working database, written in the same transaction as the rows
/// it records, never part of a written document.
///
/// One step is what one synchronous turn of the app writes — a `_write`
/// in the UI, a store call with its `holdPlaces` and every other write it
/// makes — closed at the next microtask. Undoing a step runs its log
/// backwards; the triggers record the way forward again, which becomes
/// the redo step. A new step empties the redo stack. At most [limit]
/// steps are kept.
///
/// Not recorded: the timer's target (`settings.timer_target` — a choice,
/// not an edit). A running timer writes nothing while it runs: only its
/// start, stop and edits are steps. Replacing the whole document (open,
/// new, a snapshot, a reload) is not a step and empties the history; see
/// [withoutHistory].
class UndoHistory {
  UndoHistory._(this.db, this.limit);

  /// Starts recording [db]'s writes; [of] finds it again. [clock] stamps
  /// each change.
  factory UndoHistory.attach(
    CommonDatabase db, {
    int limit = 200,
    Clock clock = systemClock,
  }) {
    final history = UndoHistory._(db, limit);
    _attached[db] = history;
    db
      ..createFunction(
        functionName: 'local_now',
        argumentCount: const AllowedArgumentCount(0),
        // Called from the triggers; it only tells the time.
        directOnly: false,
        function: (_) => history._atOverride ?? clock().millisecondsSinceEpoch,
      )
      ..execute('''
CREATE TABLE IF NOT EXISTS main.local_changes (
  seq INTEGER PRIMARY KEY,
  tbl TEXT NOT NULL,
  op TEXT NOT NULL CHECK (op IN ('i', 'u', 'd')),
  row_old INTEGER,
  row_new INTEGER,
  old TEXT,
  new TEXT,
  at INTEGER NOT NULL
);''')
      // The last seq handed out: never handed out again, even after the
      // rows are gone.
      ..execute(
        'CREATE TABLE IF NOT EXISTS main.local_seq (n INTEGER NOT NULL);',
      )
      ..execute(
        'INSERT INTO main.local_seq (n) '
        'SELECT 0 WHERE NOT EXISTS (SELECT 1 FROM main.local_seq);',
      )
      // The last change the document has ([markSynced]).
      ..execute(
        'CREATE TABLE IF NOT EXISTS main.local_sync '
        '(synced INTEGER NOT NULL);',
      )
      ..execute(
        'INSERT INTO main.local_sync (synced) '
        'SELECT 0 WHERE NOT EXISTS (SELECT 1 FROM main.local_sync);',
      )
      // The saves of late, and the changes each brought ([markSynced]).
      ..execute(
        'CREATE TABLE IF NOT EXISTS main.local_saves '
        '(saved_at INTEGER NOT NULL, after INTEGER NOT NULL);',
      );
    // A history starts empty; the changes not yet in the document stay
    // (they outlive a restart, as the edits do).
    history
      .._createTriggers()
      .._end = history._lastSeq()
      .._writes = db.updatesSync.listen(history._onUpdate);
    return history;
  }

  /// The history recording [db], if any.
  static UndoHistory? of(CommonDatabase db) => _attached[db];

  static final _attached = Expando<UndoHistory>('undo history');

  final CommonDatabase db;

  /// The most steps kept; the oldest go first.
  final int limit;

  final _undo = <_Step>[];
  final _redo = <_Step>[];
  final _changes = StreamController<void>.broadcast(sync: true);
  StreamSubscription<SqliteUpdate>? _writes;

  /// The last log row already in a step.
  int _end = 0;
  bool _closing = false;
  bool _replaying = false;
  bool _suspended = false;

  /// Fires when [canUndo] or [canRedo] may have changed, and after an
  /// [undo] or [redo] changed the rows (views read again).
  Stream<void> get changes => _changes.stream;

  bool get canUndo {
    _closeStep();
    return _undo.isNotEmpty;
  }

  bool get canRedo {
    _closeStep();
    return _redo.isNotEmpty;
  }

  /// Takes back the last step; false when there is none.
  bool undo() => _move(_undo, _redo);

  /// Does the last undone step again; false when there is none.
  bool redo() => _move(_redo, _undo);

  /// Forgets every step — and every change: the rows were replaced
  /// wholesale (a document read in is where changes count from again).
  ///
  /// With [keepSaves] the rows read in are a newer version of the same
  /// document that has this device's saves: those stay taken back for
  /// their time ([markSynced]) — a third device may yet write over them.
  void clear({bool keepSaves = false}) {
    _closeStep();
    _undo.clear();
    _redo.clear();
    _end = _lastSeq();
    _setSynced(_end);
    if (keepSaves) {
      _prune();
    } else {
      // Whole: nothing of it is heard row by row.
      db.execute('DELETE FROM main.local_changes;');
      _forgetSaves();
    }
    _emit();
  }

  /// The last change logged.
  int get lastSeq => _lastSeq();

  /// The last change the bound document has.
  int get synced =>
      db.select('SELECT synced FROM main.local_sync;').first.columnAt(0) as int;

  /// Whether there is a document elsewhere to bring the changes to (a
  /// bound document). Without one, a change is kept only while undo needs
  /// it; with one, until it is in the document ([markSynced]).
  bool get syncing => _syncing;
  set syncing(bool on) {
    _syncing = on;
    if (!on) {
      _setSynced(_lastSeq());
      _forgetSaves();
    }
    _prune();
  }

  bool _syncing = false;

  /// While set, the time each logged change is stamped with ([stampedAt]).
  int? _atOverride;

  /// Runs [body] with every change it logs dated [ms]: a merge replays
  /// this device's changes at the times they were made.
  R stampedAt<R>(int ms, R Function() body) {
    final was = _atOverride;
    _atOverride = ms;
    try {
      return body();
    } finally {
      _atOverride = was;
    }
  }

  /// A merge with another device's copy (`rebaseOnto`): [replaceRows] puts
  /// the other copy's rows in place, unrecorded, and the changes this
  /// device had not saved leave the log; [replay] then writes them again
  /// on top, recorded — the log is again what this device adds to the
  /// rows now under it. Undo starts over (its steps were of the rows
  /// before). One savepoint: a failure leaves everything as it was.
  T rebase<T>({
    required void Function() replaceRows,
    required T Function() replay,
  }) {
    _closeStep();
    final wasReplaying = _replaying;
    _replaying = true; // no step for any of it
    db.execute('SAVEPOINT rebase;');
    try {
      _dropTriggers();
      try {
        replaceRows();
        db.execute('DELETE FROM main.local_changes WHERE seq > ?;', [synced]);
      } finally {
        _createTriggers();
      }
      final result = replay();
      db.execute('RELEASE rebase;');
      return result;
    } catch (_) {
      // All of it or none: the rows, the log and its numbers as they were.
      db
        ..execute('ROLLBACK TO rebase;')
        ..execute('RELEASE rebase;');
      rethrow;
    } finally {
      _replaying = wasReplaying;
      _undo.clear();
      _redo.clear();
      _end = _lastSeq();
      _prune();
      _emit();
    }
  }

  /// The document now has every change up to [seq] (a save went out that
  /// held them): those leave the log once undo no longer needs them.
  ///
  /// A save stamped [savedAt] stays taken back for [keepSavesFor]: until
  /// then another device may write over it unseen, or a cloud app hand out
  /// the document from before it ([missedBy]).
  void markSynced(int seq, {int? savedAt}) {
    final after = synced;
    _setSynced(seq);
    if (savedAt != null && seq > after) {
      _onOwnTables(
        () => db
          ..execute('INSERT INTO main.local_saves VALUES (?, ?);', [
            savedAt,
            after,
          ])
          ..execute('DELETE FROM main.local_saves WHERE saved_at < ?;', [
            savedAt - keepSavesFor.inMilliseconds,
          ]),
      );
    }
    _prune();
  }

  /// How long a save's changes are kept after it (유저 2026-12-02: nothing
  /// piles up).
  static const keepSavesFor = Duration(days: 1);

  /// Another copy of the document came in, holding this device's save of
  /// [savedAt] (its row of `devices` there; null: none): the changes of
  /// the saves after that one are not in it, and are [unsynced] again.
  void missedBy(int? savedAt) {
    final after = db.select(
      'SELECT MIN(after) FROM main.local_saves WHERE saved_at > ?;',
      [savedAt ?? 0],
    );
    final from = after.first.columnAt(0) as int?;
    if (from == null) return;
    _setSynced(from);
    _onOwnTables(
      () => db.execute('DELETE FROM main.local_saves WHERE saved_at > ?;', [
        savedAt ?? 0,
      ]),
    );
  }

  void _forgetSaves() =>
      _onOwnTables(() => db.execute('DELETE FROM main.local_saves;'));

  /// The changes the document does not have yet, oldest first.
  ResultSet unsynced() => db.select(
    'SELECT * FROM main.local_changes WHERE seq > ? ORDER BY seq;',
    [synced],
  );

  /// Before a save that holds every change up to [upTo]: stamps the rows
  /// those changed with when they last changed (`changed_at`, for a merge
  /// with another device's copy), and writes [device]'s row of `devices`
  /// — its last edit and this save, [now] — dropping the rows of devices
  /// that have not saved for [forgetDevicesAfter]. Neither is a change.
  ///
  /// Answers the save's stamp: [now], but always after this device's last
  /// one, whatever its clock does — a save is known by it ([missedBy]).
  int stamp({
    required int upTo,
    required DeviceIdentity device,
    required DateTime now,
  }) {
    final changed = db.select(
      'SELECT tbl, row_new, MAX(at) AS at FROM main.local_changes '
      'WHERE seq > ? AND seq <= ? AND row_new IS NOT NULL '
      'GROUP BY tbl, row_new;',
      [synced, upTo],
    );
    final tables = tableNames(db).toSet();
    int? edited;
    db.execute('SAVEPOINT stamp;');
    try {
      for (final r in changed) {
        final table = r['tbl'] as String;
        final at = r['at'] as int;
        if (edited == null || at > edited) edited = at;
        if (!tables.contains(table)) continue;
        db.execute(
          'UPDATE main."$table" SET $changedAtColumn = ?1 '
          'WHERE rowid = ?2 AND $changedAtColumn IS NOT ?1;',
          [at, r['row_new']],
        );
      }
      final last = db.select(
        'SELECT MAX(s) FROM (SELECT saved_at AS s FROM main.devices '
        'WHERE id = ? UNION ALL SELECT saved_at FROM main.local_saves);',
        [device.id],
      );
      final saved = [
        now.millisecondsSinceEpoch,
        _lastSaved + 1,
        (last.first.columnAt(0) as int? ?? 0) + 1,
      ].reduce(max);
      _lastSaved = saved;
      db
        ..execute(
          'INSERT INTO main.devices (id, name, platform, edited_at, saved_at) '
          'VALUES (?, ?, ?, ?, ?) ON CONFLICT (id) DO UPDATE SET '
          'name = excluded.name, platform = excluded.platform, '
          'edited_at = COALESCE(excluded.edited_at, devices.edited_at), '
          'saved_at = excluded.saved_at;',
          [device.id, device.name, device.platform, edited, saved],
        )
        ..execute('DELETE FROM main.devices WHERE id <> ? AND saved_at < ?;', [
          device.id,
          saved - forgetDevicesAfter.inMilliseconds,
        ])
        ..execute('RELEASE stamp;');
      return saved;
    } catch (_) {
      db
        ..execute('ROLLBACK TO stamp;')
        ..execute('RELEASE stamp;');
      rethrow;
    }
  }

  int _lastSaved = 0;

  /// A device that has not saved the document for this long leaves its
  /// `devices` list (유저 2026-12-02: nothing piles up).
  static const forgetDevicesAfter = Duration(days: 90);

  void _setSynced(int seq) => _onOwnTables(
    () => db.execute('UPDATE main.local_sync SET synced = ?;', [seq]),
  );

  /// How many rows this log has changed for itself, apart from any write to
  /// the document: what a stamp of the document leaves out
  /// (`CatalogueDb.revision`). Counted here, not heard from the update
  /// hook, which a table emptied whole does not call.
  int get ownChanges => _ownChanges;
  int _ownChanges = 0;

  /// Runs [write], which touches this device's own tables only.
  void _onOwnTables(void Function() write) {
    int total() =>
        db.select('SELECT total_changes();').first.columnAt(0) as int;
    final before = total();
    try {
      write();
    } finally {
      _ownChanges += total() - before;
    }
  }

  /// Drops the changes the document has and no step needs.
  void _prune() {
    if (!_syncing) _setSynced(_lastSeq());
    var keepFrom = _end + 1;
    for (final s in [..._undo, ..._redo]) {
      if (s.first < keepFrom) keepFrom = s.first;
    }
    final saves = db.select('SELECT MIN(after) FROM main.local_saves;');
    final upTo = [
      synced,
      keepFrom - 1,
      ?saves.first.columnAt(0) as int?,
    ].reduce(min);
    _onOwnTables(
      () =>
          db.execute('DELETE FROM main.local_changes WHERE seq <= ?;', [upTo]),
    );
  }

  /// Stops recording.
  Future<void> detach() async {
    await _writes?.cancel();
    _dropTriggers();
    _attached[db] = null;
    await _changes.close();
  }

  bool _move(List<_Step> from, List<_Step> to) {
    _closeStep();
    if (from.isEmpty) return false;
    final step = from.removeLast();
    final before = _lastSeq();
    _replaying = true;
    db.execute('SAVEPOINT undo_replay;');
    try {
      // The steps between may pass through states the constraints only
      // accept at the end (a parent back after its child).
      db.execute('PRAGMA defer_foreign_keys = ON;');
      final changes = db.select(
        'SELECT tbl, op, row_old, row_new, old FROM main.local_changes '
        'WHERE seq BETWEEN ? AND ? ORDER BY seq DESC;',
        [step.first, step.last],
      );
      final columns = <String, List<String>>{};
      for (final c in changes) {
        final table = c['tbl'] as String;
        _putBack(
          table,
          columns[table] ??= _columns(table),
          c['op'] as String,
          c['row_old'] as int?,
          c['row_new'] as int?,
          c['old'] as String?,
        );
      }
      // Its way back was logged above, after it; the step's own rows stay
      // until the document has them ([_prune]).
      db.execute('RELEASE undo_replay;');
    } catch (_) {
      db
        ..execute('ROLLBACK TO undo_replay;')
        ..execute('RELEASE undo_replay;');
      from.add(step);
      rethrow;
    } finally {
      _replaying = false;
    }
    final after = _lastSeq();
    if (after > before) to.add(_Step(before + 1, after));
    _end = after;
    _prune();
    _emit();
    return true;
  }

  /// Runs one change backwards: the row as it was ([old] for an update or
  /// a delete), or gone (an insert).
  void _putBack(
    String table,
    List<String> cols,
    String op,
    int? rowOld,
    int? rowNew,
    String? old,
  ) {
    final on = 'main."$table"';
    String value(String c) => 'json_extract(?2, \'\$."$c"\')';
    switch (op) {
      case 'i':
        db.execute('DELETE FROM $on WHERE rowid = ?;', [rowNew]);
      case 'd':
        db.execute(
          'INSERT INTO $on (rowid, ${cols.map((c) => '"$c"').join(', ')}) '
          'VALUES (?1, ${cols.map(value).join(', ')});',
          [rowOld, old],
        );
      default:
        db.execute(
          'UPDATE $on SET rowid = ?1, '
          '${cols.map((c) => '"$c" = ${value(c)}').join(', ')} '
          'WHERE rowid = ?3;',
          [rowOld, old, rowNew],
        );
    }
  }

  List<String> _columns(String table) => [
    for (final r in db.select(
      "SELECT name FROM pragma_table_info(?, 'main');",
      [table],
    ))
      r['name'] as String,
  ];

  void _onUpdate(SqliteUpdate u) {
    if (_closing || _replaying || u.tableName != 'local_changes') return;
    _closing = true;
    scheduleMicrotask(_closeStep);
  }

  /// Makes what was logged since the last step into a new step.
  void _closeStep() {
    if (!_closing) return;
    _closing = false;
    final last = _lastSeq();
    if (last <= _end) return;
    _undo.add(_Step(_end + 1, last));
    _end = last;
    _redo.clear();
    while (_undo.length > limit) {
      _undo.removeAt(0);
    }
    _prune();
    _emit();
  }

  /// The highest log row ever written ([local_seq]: never reused).
  int _lastSeq() =>
      db.select('SELECT n FROM main.local_seq;').first.columnAt(0) as int;

  void _emit() {
    if (!_changes.isClosed) _changes.add(null);
  }

  T _withoutRecording<T>(T Function() body, {bool keepSaves = false}) {
    if (_suspended) return body();
    _closeStep();
    _suspended = true;
    _dropTriggers();
    try {
      return body();
    } finally {
      _createTriggers();
      _suspended = false;
      clear(keepSaves: keepSaves);
    }
  }

  void _createTriggers() {
    for (final table in tableNames(db)) {
      final cols = _columns(table);
      final on = 'main."$table"';
      final name = "'${table.replaceAll("'", "''")}'";
      String image(String row) =>
          'json_object(${cols.map((c) => "'$c', $row.\"$c\"").join(', ')})';
      final skipNew = _skip[table]?.call('new') ?? '1';
      final skipOld = _skip[table]?.call('old') ?? '1';
      // A row's stamp alone ([stampChanges]) is not a change.
      final changed = [
        for (final c in cols)
          if (c != changedAtColumn) 'old."$c" IS NOT new."$c"',
        'old.rowid IS NOT new.rowid',
      ].join(' OR ');
      String log(String op, String rows, String images) =>
          '''
BEGIN
  UPDATE local_seq SET n = n + 1;
  INSERT INTO local_changes (seq, tbl, op, $rows, at)
    VALUES ((SELECT n FROM local_seq), $name, '$op', $images, local_now());
END;''';
      db
        ..execute(
          'CREATE TEMP TRIGGER "undo_i_$table" AFTER INSERT ON $on '
          'WHEN $skipNew '
          '${log('i', 'row_new, new', 'new.rowid, ${image('new')}')}',
        )
        ..execute(
          'CREATE TEMP TRIGGER "undo_d_$table" AFTER DELETE ON $on '
          'WHEN $skipOld '
          '${log('d', 'row_old, old', 'old.rowid, ${image('old')}')}',
        )
        ..execute(
          'CREATE TEMP TRIGGER "undo_u_$table" AFTER UPDATE ON $on '
          'WHEN ($changed) AND $skipOld AND $skipNew '
          '${log('u', 'row_old, row_new, old, new', 'old.rowid, new.rowid, ${image('old')}, ${image('new')}')}',
        );
    }
  }

  void _dropTriggers() {
    for (final r in db.select(
      "SELECT name FROM temp.sqlite_master WHERE type = 'trigger' "
      "AND name LIKE 'undo\\_%' ESCAPE '\\';",
    )) {
      db.execute('DROP TRIGGER temp."${r['name']}";');
    }
  }

  /// Rows left out of the history, as a condition on the row (`new` or
  /// `old`) that keeps the rest.
  static final _skip = <String, String Function(String row)>{
    'settings': (row) => "$row.key <> 'timer_target'",
    // Each device writes its own row as it saves ([stamp]).
    'devices': (_) => '0',
  };
}

/// A run of log rows that undo (or redo) together.
class _Step {
  const _Step(this.first, this.last);
  final int first;
  final int last;
}

/// Runs [body] — which replaces [db]'s rows wholesale: opening a document,
/// a new one, a snapshot, a reload — without recording it, then empties
/// the history: there is nothing to undo back into ([keepSaves]:
/// [UndoHistory.clear]).
T withoutHistory<T>(
  CommonDatabase db,
  T Function() body, {
  bool keepSaves = false,
}) {
  final history = UndoHistory.of(db);
  return history == null
      ? body()
      : history._withoutRecording(body, keepSaves: keepSaves);
}
