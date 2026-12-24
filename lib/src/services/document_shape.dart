import 'package:sqlite3/common.dart';

import 'document_rows.dart';

/// Unique keys the document keeps by rule rather than by index: rows made
/// on two devices that share one are the same row.
const appKeys = <String, List<List<String>>>{
  'work_stages': [
    ['work_id', 'name'],
  ],
};

class TableShape {
  TableShape(this.name, this.cols, this.key, this.fks, this.uniques);

  final String name;
  final List<String> cols;

  /// The primary key's columns (`id` for most).
  final List<String> key;

  /// Foreign-key column → the table it points into (always its `id`).
  final Map<String, String> fks;
  final List<UniqueKey> uniques;

  bool get byId => key.length == 1 && key.single == 'id';

  /// The columns a merge compares and writes (not the stamp).
  late final data = [
    for (final c in cols)
      if (c != changedAtColumn) c,
  ];
}

class UniqueKey {
  const UniqueKey(this.name, this.cols, this.where);

  final String? name;
  final List<String> cols;
  final String? where;
}

Map<String, TableShape> readShape(CommonDatabase db) {
  final tables = <String, TableShape>{};
  for (final t in tableNames(db)) {
    final info = db.select(
      "SELECT name, pk FROM pragma_table_info(?, 'main');",
      [t],
    );
    final key = [
      for (final r
          in info.where((r) => (r['pk'] as int) > 0).toList()
            ..sort((a, b) => (a['pk'] as int).compareTo(b['pk'] as int)))
        r['name'] as String,
    ];
    final fks = {
      for (final r in db.select(
        'SELECT "from", "table" FROM pragma_foreign_key_list(?);',
        [t],
      ))
        r['from'] as String: r['table'] as String,
    };
    final uniques = <UniqueKey>[
      for (final r in db.select(
        'SELECT name, partial FROM pragma_index_list(?) '
        "WHERE \"unique\" = 1 AND origin <> 'pk';",
        [t],
      ))
        UniqueKey(
          r['name'] as String,
          _keysOf(db, r['name'] as String),
          r['partial'] == 1 ? _whereOf(db, r['name'] as String) : null,
        ),
      for (final cols in appKeys[t] ?? const <List<String>>[])
        UniqueKey(null, [for (final c in cols) '"$c"'], null),
    ];
    tables[t] = TableShape(
      t,
      [for (final r in info) r['name'] as String],
      key,
      fks,
      uniques,
    );
  }
  return tables;
}

/// An index's keys as SQL expressions over its table's columns: from its
/// SQL (an expression key: `COALESCE(scene, '')`), else its columns.
List<String> _keysOf(CommonDatabase db, String index) {
  final sql =
      db.select('SELECT sql FROM sqlite_master WHERE name = ?;', [
            index,
          ]).firstOrNull?['sql']
          as String?;
  if (sql == null) {
    return [
      for (final c in db.select(
        'SELECT name FROM pragma_index_info(?) ORDER BY seqno;',
        [index],
      ))
        '"${c['name']}"',
    ];
  }
  final open = sql.indexOf('(');
  final keys = <String>[];
  var depth = 0;
  var from = open + 1;
  for (var i = open; i < sql.length; i++) {
    final ch = sql[i];
    if (ch == '(') depth++;
    if (ch == ')' && --depth == 0) {
      keys.add(sql.substring(from, i).trim());
      break;
    }
    if (ch == ',' && depth == 1) {
      keys.add(sql.substring(from, i).trim());
      from = i + 1;
    }
  }
  return keys;
}

/// A partial index's condition, from its SQL.
String? _whereOf(CommonDatabase db, String index) {
  final sql =
      db.select('SELECT sql FROM sqlite_master WHERE name = ?;', [
            index,
          ]).firstOrNull?['sql']
          as String?;
  final m = RegExp(
    r'\bWHERE\b(.*)$',
    caseSensitive: false,
    dotAll: true,
  ).firstMatch(sql ?? '');
  return m?[1]!.replaceAll(';', '').trim();
}
