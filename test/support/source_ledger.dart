import 'package:flutter_test/flutter_test.dart';

/// One exception a ratchet lives with: how many times, and why.
typedef Owed = (int count, String reason);

const _minReason = 20;

void _reasons(Iterable<MapEntry<String, String>> reasons) {
  for (final MapEntry(key: where, value: why) in reasons) {
    expect(
      why.trim().length,
      greaterThanOrEqualTo(_minReason),
      reason: '$where: an exception says why ($_minReason letters or more)',
    );
  }
}

/// [found] (file → times, e.g. `countIn`) is exactly what [ledger]
/// owes. More than the ledger: a new copy — use the one place instead
/// of writing it down. Fewer: a debt paid — lower the ledger, so that
/// it only ever shrinks.
void expectCountsMatchLedger(
  Map<String, int> found,
  Map<String, Owed> ledger, {
  required String rule,
}) {
  _reasons(ledger.entries.map((e) => MapEntry(e.key, e.value.$2)));
  final more = [
    for (final MapEntry(key: file, value: n) in found.entries)
      if (n > (ledger[file]?.$1 ?? 0))
        '$file: $n (ledger ${ledger[file]?.$1 ?? 0})',
  ];
  expect(more, isEmpty, reason: '$rule\nnew ones — use the one place');
  final fewer = [
    for (final MapEntry(key: file, value: owed) in ledger.entries)
      if ((found[file] ?? 0) < owed.$1)
        '$file: ${found[file] ?? 0} (ledger ${owed.$1})',
  ];
  expect(fewer, isEmpty, reason: '$rule\npaid — lower the ledger to match');
}

/// The same for things that are there or not ([found], e.g. files):
/// each is in [ledger] with its reason, and the ledger names nothing
/// that is gone.
void expectSetMatchesLedger(
  Set<String> found,
  Map<String, String> ledger, {
  required String rule,
}) {
  _reasons(ledger.entries);
  expect(
    found.difference(ledger.keys.toSet()),
    isEmpty,
    reason: '$rule\nnew ones — use the one place',
  );
  expect(
    ledger.keys.toSet().difference(found),
    isEmpty,
    reason: '$rule\ngone — take them off the ledger',
  );
}
