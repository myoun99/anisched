import 'dart:async';
import 'dart:io';

import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/document_files.dart';
import 'package:anisched/src/services/document_session.dart';
import 'package:anisched/src/services/recovery_snapshots.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';

/// Two devices with one document (유저 2026-12-02): a save never writes
/// over what it has not seen — another device's newer version comes in
/// first, merged under this device's changes, both kept as snapshots.
void main() {
  late Directory tmp;
  late DocumentRef ref;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('doc_sync');
    Directory('${tmp.path}/cloud').createSync();
    ref = DocumentRef(location: '${tmp.path}/cloud/doc.anisched', name: 'doc');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<_Device> device(String name, {Duration? watchEvery}) async {
    final folder = '${tmp.path}/$name';
    Directory(folder).createSync();
    final d = _Device();
    final working = '$folder/anisched.db';
    d.db = openAppDatabase(working);
    d.log = UndoHistory.attach(d.db, clock: () => d.now);
    d.session = await DocumentSession.open(
      writer: d.db,
      workingPath: working,
      folder: folder,
      files: const PathDocumentFiles(),
      clock: () => d.now,
      autosaveDelay: const Duration(hours: 1),
      device: (id: name, name: name, platform: 'test'),
      watchEvery: watchEvery,
    );
    d.store = CatalogueStore(d.db, clock: () => d.now);
    d.changes = d.session.changes.listen(d.seen.add);
    addTearDown(d.stop);
    return d;
  }

  /// A saves a client; B opens the document.
  Future<(_Device, _Device, int)> pair({Duration? watchEvery}) async {
    final a = await device('a', watchEvery: watchEvery);
    final client = a.store.addClient('회사');
    await a.session.saveAs(ref);
    final b = await device('b');
    await b.session.openDocument(ref);
    a.seen.clear();
    return (a, b, client);
  }

  test('the second save merges: both changes, saved, both kept as '
      'snapshots', () async {
    final (a, b, client) = await pair();
    await b.turn(() => b.store.setClientColor(client, 0xFF112233));
    await b.session.save();
    await a.turn(() => a.store.renameClient(client, 'A사'));
    await a.session.save();
    expect(a.session.dirty, isFalse);
    final c = a.store.clients().single;
    expect((c.name, c.color), ('A사', 0xFF112233));
    expect(a.seen.where((x) => x == DocumentChange.merged), hasLength(1));
    expect(a.session.snapshots.list().map((s) => s.reason).toSet(), {
      SnapshotReason.mergedIn,
      SnapshotReason.beforeMerge,
    });
    // The document has both: B reads them in.
    expect(await b.session.resume(), isA<RemoteReloaded>());
    final d = b.store.clients().single;
    expect((d.name, d.color), ('A사', 0xFF112233));
    expect(
      b.db.select('SELECT id FROM devices ORDER BY id;').map((r) => r['id']),
      ['a', 'b'],
    );
  });

  test('coming back with unsaved edits: merged, then saved', () async {
    final (a, b, client) = await pair();
    await b.turn(() => b.store.setClientColor(client, 0xFF000000));
    await b.session.save();
    await a.turn(() => a.store.renameClient(client, 'A사'));
    final check = await a.session.resume();
    expect(check, isA<RemoteMerged>());
    expect(a.session.dirty, isTrue);
    await a.session.save();
    await b.session.resume();
    expect(b.store.clients().single.name, 'A사');
    expect(b.store.clients().single.color, 0xFF000000);
  });

  test('nothing unsaved: their version is read in, with the notice', () async {
    final (a, b, client) = await pair();
    await b.turn(() => b.store.renameClient(client, 'B사'));
    await b.session.save();
    expect(await a.session.resume(), isA<RemoteReloaded>());
    expect(a.store.clients().single.name, 'B사');
    expect(a.seen, contains(DocumentChange.merged));
  });

  test('every snapshot reason is found again, so the 30 days apply to it', () {
    for (final r in SnapshotReason.values) {
      expect(r.token, matches(RegExp(r'^[a-z]+$')), reason: r.name);
    }
  });

  test(
    'Save with nothing to save reads theirs in, never writes over it',
    () async {
      final (a, b, client) = await pair();
      await b.turn(() => b.store.renameClient(client, 'B사'));
      await b.session.save();
      await a.session.save(force: true);
      expect(a.store.clients().single.name, 'B사');
      expect(await b.session.resume(), isA<RemoteSame>());
    },
  );

  test(
    'a snapshot put back is not edits: it still wins, theirs kept',
    () async {
      final (a, b, client) = await pair();
      final snap = await a.session.snapshots.takeOf(
        '${tmp.path}/a/anisched.db',
        SnapshotReason.beforeReplace,
      );
      await b.turn(() => b.store.renameClient(client, 'B사'));
      await b.session.save();
      await a.session.restoreSnapshot(snap.path);
      expect(await a.session.resume(), isA<RemoteKeptLocal>());
    },
  );

  test('while in front, another device\'s save comes in by itself; not '
      'once the app has left the screen', () async {
    final (a, b, client) = await pair(
      watchEvery: const Duration(milliseconds: 40),
    );
    await b.turn(() => b.store.renameClient(client, 'B사'));
    await b.session.save();
    await _until(() => a.store.clients().single.name == 'B사');
    expect(a.seen, contains(DocumentChange.merged));
    await a.session.flush();
    a.seen.clear();
    await b.turn(() => b.store.renameClient(client, 'B사 2'));
    await b.session.save();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(a.store.clients().single.name, 'B사');
    await a.session.resume();
    expect(a.store.clients().single.name, 'B사 2');
  });
}

Future<void> _until(bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(done(), isTrue);
}

class _Device {
  DateTime now = DateTime(2026, 12, 2, 9);
  late AppDatabase db;
  late UndoHistory log;
  late DocumentSession session;
  late CatalogueStore store;
  late StreamSubscription<DocumentChange> changes;
  final seen = <DocumentChange>[];

  Future<void> turn(void Function() writes) async {
    now = now.add(const Duration(minutes: 1));
    writes();
    await Future<void>.value();
  }

  Future<void> stop() async {
    await changes.cancel();
    await session.close();
    await log.detach();
    db.close();
  }
}
