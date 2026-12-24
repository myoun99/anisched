import 'package:flutter_test/flutter_test.dart';

import '../support/dart_sources.dart';

/// The words of the table (`enum S`) nobody says: `S.word` nowhere, nor a
/// dot shorthand. A word outlives its button easily, in five languages.
List<String> unsaid(String table, Iterable<String> code) {
  final words = RegExp(r"^  ([a-z]\w*)\((?:$|')", multiLine: true)
      .allMatches(table.substring(table.indexOf('enum S {')))
      .map((m) => m[1]!)
      .toSet();
  final said = {
    for (final c in code)
      for (final m in RegExp(r'(?:\bS|(?<![\w.)\]?!]))\.(\w+)').allMatches(c))
        m[1]!,
  };
  return [...words.difference(said)];
}

void main() {
  final sources = dartSources('lib');
  final table = sources['src/ui/text/strings.dart']!;

  test('every word of the table is said somewhere', () {
    expect(unsaid(table, sources.values), isEmpty);
  });

  test('a word nobody says is caught', () {
    const table = "enum S {\n  gone('a'),\n  said('b'),\n  long(\n";
    expect(unsaid(table, ['Text(S.said.t)', 'x.gone', 'f(.long)']), ['gone']);
  });
}
