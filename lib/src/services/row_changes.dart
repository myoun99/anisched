import 'dart:convert';
import 'dart:math';

import 'package:sqlite3/common.dart';

import 'document_shape.dart';

typedef RowImage = Map<String, Object?>;

/// One row's changes since the last save: as it was ([base], null when
/// made here), as it is ([last], null when deleted here), and when each
/// column last changed.
class RowChange {
  RowChange(
    this.table, {
    required this.isNew,
    required this.base,
    required int seq,
  }) : firstSeq = seq,
       lastSeq = seq;

  final TableShape table;
  final bool isNew;
  final RowImage? base;
  final int firstSeq;
  int lastSeq;
  RowImage? last;
  int deletedAt = 0;
  final times = <String, int>{};

  int get at => [deletedAt, ...times.values].fold(0, max);
}

RowImage? imageOf(Object? json) =>
    json == null ? null : (jsonDecode(json as String) as Map).cast();

bool sameData(TableShape t, RowImage? a, RowImage? b) {
  if (a == null || b == null) return a == b;
  return t.data.every((c) => a[c] == b[c]);
}

List<RowChange> rowChanges(ResultSet changes, Map<String, TableShape> schema) {
  final current = <String, RowChange>{};
  final all = <RowChange>[];
  RowChange made(
    TableShape t,
    String k,
    RowImage? base,
    int seq, {
    required bool isNew,
  }) {
    final e = RowChange(t, isNew: isNew, base: base, seq: seq);
    current[k] = e;
    all.add(e);
    return e;
  }

  for (final c in changes) {
    final t = schema[c['tbl']];
    if (t == null) continue;
    final seq = c['seq'] as int;
    final at = c['at'] as int;
    final old = imageOf(c['old']);
    final now = imageOf(c['new']);
    switch (c['op']) {
      case 'i':
        final k = '${t.name}#${c['row_new']}';
        final e = current[k];
        if (e != null &&
            e.last == null &&
            !e.isNew &&
            sameData(t, e.base, now)) {
          // Deleted and put back as it was (undo): the same row.
          e
            ..last = now
            ..lastSeq = seq
            ..deletedAt = 0;
        } else {
          final n = made(t, k, null, seq, isNew: true)..last = now;
          for (final col in t.data) {
            n.times[col] = at;
          }
        }
      case 'u':
        final k = '${t.name}#${c['row_old']}';
        final e = current[k] ?? made(t, k, old, seq, isNew: false);
        for (final col in t.data) {
          if (old![col] != now![col]) e.times[col] = at;
        }
        e
          ..last = now
          ..lastSeq = seq;
        if (c['row_new'] != c['row_old']) {
          current
            ..remove(k)
            ..['${t.name}#${c['row_new']}'] = e;
        }
      default:
        final k = '${t.name}#${c['row_old']}';
        (current[k] ?? made(t, k, old, seq, isNew: false))
          ..last = null
          ..lastSeq = seq
          ..deletedAt = at;
    }
  }
  return all;
}
