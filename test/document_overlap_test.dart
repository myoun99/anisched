import 'dart:io';

import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/services/document_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/device.dart';

/// What the session does takes a while — another isolate reads, checks and
/// copies — and the user goes on editing meanwhile, or leaves. Nothing
/// typed in between may be lost, and nothing starts once they have left.
void main() {
  late Directory tmp;
  late DocumentRef ref;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('overlap');
    Directory('${tmp.path}/cloud').createSync();
    ref = DocumentRef(location: '${tmp.path}/cloud/doc.anisched', name: 'doc');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Set<String> clientsIn(String path) {
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      return {
        for (final r in db.select('SELECT name FROM clients;'))
          r['name'] as String,
      };
    } finally {
      db.close();
    }
  }

  Set<String> clientsOf(TestDevice d) => {
    for (final c in d.store.clients()) c.name,
  };

  /// A write at every turn of the event loop until [job] is done — so in
  /// whichever gap it has. Answers what was written.
  Future<List<String>> editingWhile(TestDevice d, Future<void> job) async {
    var done = false;
    final ended = job.whenComplete(() => done = true);
    final names = <String>[];
    while (!done) {
      await Future<void>.delayed(Duration.zero);
      if (done) break;
      final name = 'typed ${names.length}';
      d.store.addClient(name);
      names.add(name);
    }
    await ended;
    return names;
  }

  /// [run] with one write in it, [steps] times over on devices of their
  /// own, a little later each time: from its start to its end. [check]
  /// has the device and what was written.
  Future<void> oneEditAnywhere(
    Future<TestDevice> Function(Directory root) prepare,
    Future<void> Function(TestDevice a) run,
    Future<void> Function(TestDevice a, String typed) check, {
    int steps = 12,
  }) async {
    var length = Duration.zero;
    for (var i = -1; i < steps; i++) {
      final root = Directory('${tmp.path}/run$i')..createSync();
      Directory('${root.path}/cloud').createSync();
      final a = await prepare(root);
      final job = run(a);
      if (i < 0) {
        final w = Stopwatch()..start();
        await job;
        length = w.elapsed;
        continue;
      }
      await Future<void>.delayed(length * (i / steps));
      final typed = 'typed at $i';
      a.store.addClient(typed);
      await job;
      await check(a, typed);
    }
  }

  /// Two devices on one document, nothing unsaved on either.
  Future<(TestDevice, TestDevice)> pair() async {
    final a = await TestDevice.open(tmp, 'a');
    a.store.addClient('first');
    await a.session.saveAs(ref);
    final b = await TestDevice.open(tmp, 'b');
    await b.session.openDocument(ref);
    return (a, b);
  }

  group('typed while', () {
    test('another device\'s version is read in: merged with it', () async {
      final (a, b) = await pair();
      await b.turn(() => b.store.addClient('theirs'));
      await b.session.save();
      final typed = await editingWhile(a, a.session.resume());
      expect(clientsOf(a), {'first', 'theirs', ...typed});
      await a.session.save();
      expect(clientsIn(ref.location), {'first', 'theirs', ...typed});
    });

    test('another device\'s version is read in, at any moment of it', () async {
      await oneEditAnywhere(
        (root) async {
          final ref = DocumentRef(
            location: '${root.path}/cloud/doc.anisched',
            name: 'doc',
          );
          final a = await TestDevice.open(root, 'a');
          a.store.addClient('first');
          await a.session.saveAs(ref);
          final b = await TestDevice.open(root, 'b');
          await b.session.openDocument(ref);
          await b.turn(() => b.store.addClient('theirs'));
          await b.session.save();
          return a;
        },
        (a) => a.session.resume(),
        (a, typed) async {
          expect(clientsOf(a), {'first', 'theirs', typed});
          expect(a.session.dirty, isTrue, reason: typed);
          await a.session.save();
          expect(clientsIn(a.session.document!.location), contains(typed));
        },
      );
    });

    test('two versions are merged: all three', () async {
      final (a, b) = await pair();
      await b.turn(() => b.store.addClient('theirs'));
      await b.session.save();
      await a.turn(() => a.store.addClient('mine'));
      final typed = await editingWhile(a, a.session.resume());
      expect(clientsOf(a), {'first', 'theirs', 'mine', ...typed});
    });

    test('it is saved: in the next save', () async {
      final (a, b) = await pair();
      await b.turn(() => b.store.addClient('theirs'));
      await b.session.save();
      await a.turn(() => a.store.addClient('mine'));
      final typed = await editingWhile(a, a.session.save());
      expect(a.session.dirty, isTrue);
      await a.session.save();
      expect(clientsIn(ref.location), {'first', 'theirs', 'mine', ...typed});
    });

    for (final (what, dirty) in [('nothing', false), ('an edit', true)]) {
      for (final (job, run) in <(String, Future<void> Function(TestDevice))>[
        (
          'another document is opened',
          (a) => a.session.openDocument(
            DocumentRef(location: '${tmp.path}/other.anisched', name: 'other'),
          ),
        ),
        ('a new document is started', (a) => a.session.startUntitled()),
        (
          'a snapshot is put back',
          (a) => a.session.restoreSnapshot('${tmp.path}/other.anisched'),
        ),
      ]) {
        test('$job, with $what unsaved: kept somewhere', () async {
          final (a, _) = await pair();
          final other = await TestDevice.open(tmp, 'other');
          other.store.addClient('of the other');
          await other.session.saveAs(
            DocumentRef(location: '${tmp.path}/other.anisched', name: 'other'),
          );
          if (dirty) await a.turn(() => a.store.addClient('mine'));
          final typed = await editingWhile(a, run(a));
          final kept = {
            ...clientsOf(a),
            ...clientsIn(ref.location),
            for (final s in a.session.snapshots.list()) ...clientsIn(s.path),
          };
          expect(kept, containsAll([if (dirty) 'mine', ...typed]));
        });
      }
    }
  });
  for (final (job, run) in <(String, Future<void> Function(TestDevice))>[
    (
      'another document opened',
      (a) => a.session.openDocument(
        DocumentRef(location: '${a.root}/other.anisched', name: 'other'),
      ),
    ),
    ('a new document started', (a) => a.session.startUntitled()),
    (
      'a snapshot put back',
      (a) => a.session.restoreSnapshot('${a.root}/other.anisched'),
    ),
  ]) {
    test('$job, one edit at any moment of it: kept somewhere', () async {
      await oneEditAnywhere(
        (root) async {
          final other = await TestDevice.open(root, 'other');
          await other.session.saveAs(
            DocumentRef(location: '${root.path}/other.anisched', name: 'other'),
          );
          final a = await TestDevice.open(root, 'a');
          a.store.addClient('first');
          await a.session.saveAs(
            DocumentRef(
              location: '${root.path}/cloud/doc.anisched',
              name: 'doc',
            ),
          );
          await a.turn(() => a.store.addClient('mine'));
          return a;
        },
        run,
        (a, typed) async {
          final kept = {
            ...clientsOf(a),
            ...clientsIn('${a.root}/cloud/doc.anisched'),
            for (final s in a.session.snapshots.list()) ...clientsIn(s.path),
          };
          expect(kept, containsAll(['first', 'mine', typed]));
        },
      );
    });
  }

  test('the open document opened again keeps what was unsaved', () async {
    final (a, _) = await pair();
    await a.turn(() => a.store.addClient('mine'));
    await a.session.openDocument(ref);
    expect(clientsOf(a), {'first', 'mine'});
    expect(clientsIn(ref.location), {'first', 'mine'});
    expect(a.session.dirty, isFalse);
  });

  test('typed while the first save is placed: saved by itself', () async {
    final a = await TestDevice.open(tmp, 'a', autosaveDelay: Duration.zero);
    a.store.addClient('first');
    await a.session.saveAsPlaced((staged, _) async {
      File(staged).copySync(ref.location);
      a.store.addClient('typed');
      return ref;
    }, name: 'doc');
    expect(a.session.dirty, isTrue);
    await a.session.changes.firstWhere((_) => !a.session.dirty);
    expect(clientsIn(ref.location), {'first', 'typed'});
  });

  group('once the app has left the screen', () {
    /// [files] is held at [gate] by a check of [a]'s, another device's
    /// version waiting; the app leaves; the check goes on.
    Future<(TestDevice, HeldFiles)> leftDuring(
      String gate, {
      bool atomically = true,
      Future<void> Function(TestDevice a)? leave,
    }) async {
      final files = HeldFiles(replacesAtomically: atomically);
      final a = await TestDevice.open(
        tmp,
        'a',
        files: files,
        watchEvery: const Duration(milliseconds: 1),
      );
      a.store.addClient('first');
      await a.session.saveAs(ref);
      final b = await TestDevice.open(tmp, 'b');
      await b.session.openDocument(ref);
      // Held before theirs is there: the check that meets it is this one.
      final met = files.hold('stat');
      await met;
      await b.turn(() => b.store.addClient('theirs'));
      await b.session.save();
      if (gate != 'stat') {
        final next = files.hold(gate);
        files.release('stat');
        await next;
      }
      final left = (leave ?? (a) => a.session.flush())(a);
      files.release(gate);
      await left;
      return (a, files);
    }

    /// Long enough for many checks, were there any.
    Future<void> manyChecks() =>
        Future<void>.delayed(const Duration(milliseconds: 50));

    for (final gate in ['stat', 'read']) {
      test('a check at its $gate brings nothing in, and no other follows; '
          'back in front, it does', () async {
        final (a, files) = await leftDuring(gate);
        files.calls.clear();
        await manyChecks();
        expect(files.calls, isEmpty);
        expect(clientsOf(a), {'first'});
        expect(await a.session.resume(), isA<RemoteReloaded>());
        expect(clientsOf(a), {'first', 'theirs'});
        files.calls.clear();
        await manyChecks();
        expect(files.calls, isNotEmpty, reason: 'watching again');
      });

      test('closed at its $gate: the same', () async {
        final (a, files) = await leftDuring(
          gate,
          leave: (a) => a.session.close(),
        );
        files.calls.clear();
        await manyChecks();
        expect(files.calls, isEmpty);
        expect(clientsOf(a), {'first'});
      });
    }

    test('checks do not line up behind a slow one', () async {
      final files = HeldFiles();
      final a = await TestDevice.open(
        tmp,
        'a',
        files: files,
        watchEvery: const Duration(milliseconds: 1),
      );
      await a.session.saveAs(ref);
      await files.hold('stat');
      await manyChecks();
      final left = a.session.flush();
      files.calls.clear();
      files.release('stat');
      await left;
      expect(files.calls, isEmpty);
    });

    for (final (held, what) in [
      ('stat', 'waiting to look'),
      ('read', 'reading theirs'),
    ]) {
      test('where a write is not atomic, an autosave $what writes nothing; '
          'back in front, both are saved', () async {
        final files = HeldFiles(replacesAtomically: false);
        final a = await TestDevice.open(
          tmp,
          'a',
          files: files,
          autosaveDelay: Duration.zero,
        );
        a.store.addClient('first');
        await a.session.saveAs(ref);
        final b = await TestDevice.open(tmp, 'b');
        await b.session.openDocument(ref);
        await b.turn(() => b.store.addClient('theirs'));
        await b.session.save();
        final met = files.hold(held);
        await a.turn(() => a.store.addClient('mine'));
        await met;
        files.calls.clear();
        final left = a.session.flush();
        files.release(held);
        await left;
        a.store.addClient('after leaving');
        await manyChecks();
        expect(files.calls, isNot(contains('write')));
        expect(a.session.dirty, isTrue);
        expect(clientsOf(a), {'first', 'mine', 'after leaving'});
        await a.session.resume();
        await a.session.save();
        expect(clientsOf(a), {'first', 'theirs', 'mine', 'after leaving'});
        expect(clientsIn(ref.location), clientsOf(a));
      });
    }
  });
}
