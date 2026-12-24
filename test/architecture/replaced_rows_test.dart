import 'package:flutter_test/flutter_test.dart';

import '../support/dart_sources.dart';

/// Other rows take the place of the working ones in one way
/// (`_replaceRows` of the session: it keeps what is unsaved first), and
/// with no `await` between looking for unsaved work and doing it: what is
/// typed in such a gap would be gone, or only in a snapshot.
void main() {
  const session = 'src/services/document_session_io.dart';

  /// What puts other rows in place, outside [session]'s one way.
  Set<String> byHand(Map<String, String> sources) => {
    for (final MapEntry(key: file, value: code) in sources.entries)
      if (file != 'src/services/document_codec.dart' &&
          file != 'src/services/document_merge.dart')
        for (final m in RegExp(
          r'(_replaceRows\(\s*\(\) =>\s*)?\b(importDocumentInto|rebaseOnto)\(',
        ).allMatches(code))
          if (file != session || m.group(1) == null) '$file: ${m.group(2)}',
  };

  /// The replacements in [code] with an `await` after the last look for
  /// unsaved work: the statement each follows.
  List<String> afterWaiting(String code) {
    final out = <String>[];
    for (final m in RegExp(
      r'(?<!void )\b_replace(Rows|Content)\(',
    ).allMatches(code)) {
      final before = code.substring(0, m.start);
      // Of its own function; one without an `await` is asked at its calls.
      final start = before.lastIndexOf(RegExp(r'\n  (?=\S)[^\n]*\{\n'));
      final body = before.substring(start);
      final wait = body.lastIndexOf('await ');
      if (wait < 0) continue;
      final since = body.substring(wait);
      if (!RegExp(
        r'^await _(keepUnsavedWork|snapshotOfAll)\(|\b_(dirty|unkept)\b',
      ).hasMatch(since)) {
        out.add(since.split('\n').first);
      }
    }
    return out;
  }

  final sources = dartSources('lib');

  test('rows are replaced in one way', () {
    expect(byHand(sources), isEmpty);
    expect(
      RegExp(r'_replaceRows\(\s*\(\) =>').allMatches(sources[session]!),
      hasLength(2),
      reason: 'a document read in, and a merge: is the pattern stale?',
    );
  });

  test('… and right after looking for unsaved work', () {
    expect(afterWaiting(sources[session]!), isEmpty);
    expect(
      RegExp(r'\b_replaceContent\(').allMatches(sources[session]!),
      hasLength(5),
      reason: 'its own, and open, new, put back and read in',
    );
  });

  test('planted ones are caught', () {
    expect(
      byHand({
        session: '_notAnEdit(() => importDocumentInto(_writer, path));',
        'src/controllers/new.dart': 'rebaseOnto(db, remotePath: a);',
      }),
      hasLength(2),
    );
    expect(
      afterWaiting('''
class S {
  Future<void> open() async {
    await _keepUnsavedWork();
    _replaceContent(a);
  }
  Future<void> read() async {
    if (!_dirty) {
      await prepareImport(a);
      _replaceContent(a);
    }
  }
  Future<void> fresh() async {
    await _keepUnsavedWork();
    await _files.stat(ref);
    _replaceContent(a);
  }
}
'''),
      ['await prepareImport(a);', 'await _files.stat(ref);'],
    );
  });
}
