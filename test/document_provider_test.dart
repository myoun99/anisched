import 'dart:io';

import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/services/document_files.dart';
import 'package:anisched/src/services/document_session.dart';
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
