import 'dart:io';

import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/services/document_files.dart';
import 'package:anisched/src/services/document_session.dart';
import 'package:anisched/src/services/recovery_snapshots.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/device.dart';

/// A phone reaches the document through a cloud app, whose word on size
/// and time may be from before the computer's save (유저 2027-01-01: the
/// phone kept showing the old data).
void main() {
  late Directory tmp;
  late DocumentRef ref;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('doc_provider');
    ref = DocumentRef(location: '${tmp.path}/doc.anisched', name: 'doc');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  /// The computer saves a client; the phone opens it, its provider still
  /// telling that version's size and time ever after.
  Future<(TestDevice, TestDevice, HeldFiles, int)> pair({
    Duration? watchEvery,
  }) async {
    final pc = await TestDevice.open(tmp, 'pc');
    final client = pc.store.addClient('회사');
    await pc.session.saveAs(ref);
    final files = HeldFiles(statIsCurrent: false);
    final phone = await TestDevice.open(
      tmp,
      'phone',
      files: files,
      watchEvery: watchEvery,
    );
    await phone.session.openDocument(ref);
    files.remembered = await const PathDocumentFiles().stat(ref);
    phone.seen.clear();
    return (pc, phone, files, client);
  }

  test('opened with a provider that remembers the old version: the new one '
      'is read all the same', () async {
    final (pc, phone, _, client) = await pair();
    await pc.turn(() => pc.store.renameClient(client, 'B사'));
    await pc.session.save();
    expect(await phone.session.resume(), isA<RemoteReloaded>());
    expect(phone.store.clients().single.name, 'B사');
  });

  test('a save does not write over the version the provider did not '
      'mention', () async {
    final (pc, phone, files, client) = await pair();
    await pc.turn(() => pc.store.setClientColor(client, 0xFF112233));
    await pc.session.save();
    await phone.turn(() => phone.store.renameClient(client, 'B사'));
    final before = files.calls.length;
    // The provider's word stays the old one until the write.
    final write = files.hold('write');
    final saving = phone.session.save();
    await write;
    files.remembered = null;
    files.release('write');
    await saving;
    expect(files.calls.skip(before), containsAllInOrder(['read', 'write']));
    await pc.session.resume();
    final c = pc.store.clients().single;
    expect((c.name, c.color), ('B사', 0xFF112233));
  });

  test('told of a change, the phone looks without waiting for its '
      'turn', () async {
    final (pc, phone, files, client) = await pair(
      watchEvery: const Duration(hours: 1),
    );
    await pc.turn(() => pc.store.renameClient(client, 'B사'));
    await pc.session.save();
    final came = phone.session.changes.firstWhere(
      (c) => c == DocumentChange.merged,
    );
    files.told.add(null);
    await came.timeout(const Duration(seconds: 10));
    expect(phone.store.clients().single.name, 'B사');
  });

  test('offline is not trouble: the same as before, and a save still goes '
      'to the provider', () async {
    final (_, phone, files, client) = await pair();
    files.offline = true;
    expect(await phone.session.resume(), isA<RemoteSame>());
    await phone.turn(() => phone.store.renameClient(client, 'B사'));
    final write = files.hold('write');
    final saving = phone.session.save();
    await write;
    files.remembered = null;
    files.release('write');
    await saving;
    expect(phone.session.dirty, isFalse);
  });

  test('the version from before this device\'s own save, handed out again, '
      'is not news', () async {
    final (_, phone, files, client) = await pair();
    final old = '${tmp.path}/old';
    File(ref.location).copySync(old);
    files.remembered = null;
    await phone.turn(() => phone.store.renameClient(client, 'B사'));
    await phone.session.save();
    files.served = old;
    expect(await phone.session.resume(), isA<RemoteSame>());
    expect(phone.store.clients().single.name, 'B사');
  });

  test('a provider that hands out the version before this device\'s save, '
      'with its time: the save stays', () async {
    final (_, phone, files, client) = await pair();
    final old = '${tmp.path}/old';
    File(ref.location).copySync(old);
    final oldStat = files.remembered;
    files.remembered = null;
    await phone.turn(() => phone.store.renameClient(client, 'B사'));
    await phone.session.save();
    files
      ..served = old
      ..remembered = oldStat;
    expect(await phone.session.resume(), isA<RemoteMerged>());
    expect(phone.store.clients().single.name, 'B사');
    expect(phone.session.dirty, isTrue, reason: 'to be written again');
  });

  /// Both save on the version they know; the later file wins the place.
  Future<(TestDevice, TestDevice, int)> atOnce() async {
    final pc = await TestDevice.open(tmp, 'pc');
    final client = pc.store.addClient('회사');
    await pc.session.saveAs(ref);
    final phone = await TestDevice.open(tmp, 'phone');
    await phone.session.openDocument(ref);
    final before = '${tmp.path}/before';
    File(ref.location).copySync(before);
    await pc.turn(() => pc.store.renameClient(client, 'B사'));
    await pc.session.save();
    // The phone has not been brought the computer's save yet.
    File(before).copySync(ref.location);
    await phone.turn(() => phone.store.setClientColor(client, 0xFF112233));
    await phone.session.save();
    return (pc, phone, client);
  }

  test('two saves at one moment: the one written over comes back, and both '
      'devices end up the same', () async {
    final (pc, phone, _) = await atOnce();
    expect(await pc.session.resume(), isA<RemoteMerged>());
    await pc.session.save();
    expect(await phone.session.resume(), isA<RemoteReloaded>());
    for (final d in [pc, phone]) {
      final c = d.store.clients().single;
      expect((c.name, c.color), ('B사', 0xFF112233));
      expect(d.session.dirty, isFalse);
      // Settled: nobody has anything more to say.
      expect(await d.session.resume(), isA<RemoteSame>());
    }
  });

  test('the same, opened again by hand', () async {
    final (pc, _, _) = await atOnce();
    await pc.session.openDocument(ref);
    final c = pc.store.clients().single;
    expect((c.name, c.color), ('B사', 0xFF112233));
    expect(pc.session.dirty, isTrue);
  });

  test('the same, and edited since', () async {
    final (pc, phone, client) = await atOnce();
    await pc.turn(() => pc.store.addClient('새 회사'));
    await pc.session.save();
    await phone.session.resume();
    expect(phone.store.clients().map((c) => c.name).toSet(), {'B사', '새 회사'});
    expect(
      phone.store.clients().firstWhere((c) => c.id == client).color,
      0xFF112233,
    );
  });

  test('a snapshot put back on one device is not undone by the other\'s '
      'saves', () async {
    final pc = await TestDevice.open(tmp, 'pc');
    final client = pc.store.addClient('회사');
    await pc.session.saveAs(ref);
    final phone = await TestDevice.open(tmp, 'phone');
    await phone.session.openDocument(ref);
    final snapshot = await pc.session.snapshots.takeOf(
      '${tmp.path}/pc/anisched.db',
      SnapshotReason.beforeReplace,
    );
    await phone.turn(() => phone.store.renameClient(client, 'B사'));
    await phone.session.save();
    await pc.session.resume();
    await pc.session.restoreSnapshot(snapshot.path);
    await pc.session.save();
    expect(await phone.session.resume(), isA<RemoteReloaded>());
    expect(phone.store.clients().single.name, '회사');
  });

  test('a save\'s changes are kept for a day, no longer', () async {
    final pc = await TestDevice.open(tmp, 'pc');
    final client = pc.store.addClient('회사');
    await pc.session.saveAs(ref);
    int kept() =>
        pc.db.select('SELECT COUNT(*) FROM local_saves;').single.columnAt(0)
            as int;
    await pc.turn(() => pc.store.renameClient(client, 'A'));
    await pc.session.save();
    final before = kept();
    pc.now = pc.now.add(const Duration(days: 2));
    await pc.turn(() => pc.store.renameClient(client, 'B'));
    await pc.session.save();
    expect((before, kept()), (1, 1));
  });

  test('a provider that never answers holds up neither a save nor the next '
      'look', () async {
    final (pc, phone, files, client) = await pair();
    final asked = files.hold('read');
    final look = phone.session.resume();
    await asked;
    expect(await look, isA<RemoteSame>());
    files.remembered = null;
    await phone.turn(() => phone.store.renameClient(client, 'B사'));
    await phone.session.save();
    expect(phone.session.dirty, isFalse);
    files.release('read');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await pc.turn(() => pc.store.renameClient(client, 'C사'));
    await pc.session.resume();
    await pc.session.save();
    await phone.session.resume();
    expect(phone.store.clients().single.name, pc.store.clients().single.name);
  });

  test('a real path: the same size and second, another content', () async {
    final pc = await TestDevice.open(tmp, 'pc');
    final client = pc.store.addClient('회사');
    await pc.session.saveAs(ref);
    final files = HeldFiles();
    final phone = await TestDevice.open(tmp, 'phone', files: files);
    await phone.session.openDocument(ref);
    files.remembered = await const PathDocumentFiles().stat(ref);
    await pc.turn(() => pc.store.renameClient(client, 'B사'));
    await pc.session.save();
    expect(await phone.session.resume(), isA<RemoteReloaded>());
  });

  test('a real path tells of a replaced document', () async {
    final pc = await TestDevice.open(tmp, 'pc');
    final client = pc.store.addClient('회사');
    await pc.session.saveAs(ref);
    final told = const PathDocumentFiles().changes(ref).first;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await pc.turn(() => pc.store.renameClient(client, 'B사'));
    await pc.session.save();
    await told.timeout(const Duration(seconds: 10));
  });
}
