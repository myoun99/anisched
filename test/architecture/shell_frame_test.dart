import 'package:flutter_test/flutter_test.dart';

import '../support/dart_sources.dart';

/// The shell says which screen goes where, no more: what is shown and
/// read is the CatalogueController's, what the user can do PlanActions'.
/// The two charts take what they draw and do from outside: they reach
/// neither the document nor the controller.
final _notTheShells = {
  'asks something itself': RegExp(
    r'\b(ask[A-Z]\w*|pickDay|pickTime|confirmDelete|show(?!Notice|MainMenu|ViewWindow)\w*)\(',
  ),
  'reads or writes the document itself': RegExp(
    r'\b(store|reader)\s*[!?]?\s*\.\s*\w+',
  ),
  'waits for an answer': RegExp(r'\bawait\b'),
  'makes dates': RegExp(r'\bDateTime\('),
};

final _notTheCharts = {
  'reaches the document': RegExp(
    r'\b(CatalogueStore|CatalogueReader|CatalogueController|PlanActions)\b',
  ),
};

List<String> broken(String code, Map<String, RegExp> rules) => [
  for (final MapEntry(key: what, value: by) in rules.entries)
    if (by.firstMatch(code) case final m?) '$what: ${m[0]}',
];

void main() {
  final sources = dartSources('lib');

  test('the shell only places screens', () {
    expect(broken(sources['src/ui/shell.dart']!, _notTheShells), isEmpty);
  });

  test('the charts draw and tell, reaching nothing', () {
    final charts = [
      for (final f in sources.keys)
        if (RegExp(r'^src/ui/views/(chart\w*|timeline_view|work_view)\.dart$')
            .hasMatch(f))
          f,
    ];
    expect(charts.length, greaterThan(6));
    for (final f in charts) {
      expect(broken(sources[f]!, _notTheCharts), isEmpty, reason: f);
    }
  });

  test('planted breaks are caught', () {
    expect(
      broken('''
final d = await pickDay(context);
widget.store?.setDue(DateTime(2026));
''', _notTheShells),
      hasLength(_notTheShells.length),
    );
    expect(broken('final CatalogueStore store;', _notTheCharts), hasLength(1));
  });
}
