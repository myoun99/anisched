import 'dart:async';

import 'package:sqlite3/common.dart';

import '../core/clock.dart';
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
        function: (_) => clock().millisecondsSinceEpoch,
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
      // A history starts empty.
      ..execute('DELETE FROM main.local_changes;');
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

  /// Forgets every step.
  void clear() {
    _closeStep();
    db.execute('DELETE FROM main.local_changes;');
    _undo.clear();
    _redo.clear();
    _end = _lastSeq();
    _emit();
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
      // Its way forward was logged above, after it.
      db
        ..execute('DELETE FROM main.local_changes WHERE seq BETWEEN ? AND ?;', [
          step.first,
          step.last,
        ])
        ..execute('RELEASE undo_replay;');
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
    for (final s in _redo) {
      _forget(s);
    }
    _redo.clear();
    while (_undo.length > limit) {
      _forget(_undo.removeAt(0));
    }
    _emit();
  }

  void _forget(_Step s) => db.execute(
    'DELETE FROM main.local_changes WHERE seq BETWEEN ? AND ?;',
    [s.first, s.last],
  );

  /// The highest log row ever written ([local_seq]: never reused).
  int _lastSeq() =>
      db.select('SELECT n FROM main.local_seq;').first.columnAt(0) as int;

  void _emit() {
    if (!_changes.isClosed) _changes.add(null);
  }

  T _withoutRecording<T>(T Function() body) {
    if (_suspended) return body();
    _closeStep();
    _suspended = true;
    _dropTriggers();
    try {
      return body();
    } finally {
      _createTriggers();
      _suspended = false;
      clear();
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
      final changed = [
        for (final c in cols) 'old."$c" IS NOT new."$c"',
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
/// the history: there is nothing to undo back into.
T withoutHistory<T>(CommonDatabase db, T Function() body) {
  final history = UndoHistory.of(db);
  return history == null ? body() : history._withoutRecording(body);
}
