import 'dart:async';
import 'dart:io';

import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/document_files.dart';
import 'package:anisched/src/services/document_session.dart';
import 'package:anisched/src/services/undo_history.dart';
import 'package:flutter_test/flutter_test.dart';

/// One device of a test with several: its own working database, change
/// log and clock, and a session on the document they share.
class TestDevice {
  DateTime now = DateTime(2026, 12, 2, 9);

  /// The folder the test's devices share.
  late String root;
  late AppDatabase db;
  late UndoHistory log;
  late DocumentSession session;
  late CatalogueStore store;
  late StreamSubscription<DocumentChange> _changes;

  /// What the session has said, in order.
  final seen = <DocumentChange>[];

  static Future<TestDevice> open(
    Directory root,
    String name, {
    Duration? watchEvery,
    Duration autosaveDelay = const Duration(hours: 1),
    DocumentFiles files = const PathDocumentFiles(),
  }) async {
    final folder = '${root.path}/$name';
    Directory(folder).createSync();
    final d = TestDevice()..root = root.path;
    final working = '$folder/anisched.db';
    d.db = openAppDatabase(working);
    d.log = UndoHistory.attach(d.db, clock: () => d.now);
    d.session = await DocumentSession.open(
      writer: d.db,
      workingPath: working,
      folder: folder,
      files: files,
      clock: () => d.now,
      autosaveDelay: autosaveDelay,
      device: (id: name, name: name, platform: 'test'),
      watchEvery: watchEvery,
    );
    d.store = CatalogueStore(d.db, clock: () => d.now);
    d._changes = d.session.changes.listen(d.seen.add);
    addTearDown(d.stop);
    return d;
  }

  /// One write of the user's, a minute after the last.
  Future<void> turn(void Function() writes) async {
    now = now.add(const Duration(minutes: 1));
    writes();
    await Future<void>.value();
  }

  bool _stopped = false;

  /// At the end of the test at the latest.
  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    await _changes.cancel();
    await session.close();
    await log.detach();
    db.close();
  }
}

/// The document's file handed over in the order a test sets: each call
/// whose name was given to [hold] waits until [release].
class HeldFiles implements DocumentFiles {
  HeldFiles({this.replacesAtomically = true, this.statIsCurrent = true});

  final _real = const PathDocumentFiles();
  final _gates = <String, Completer<void>>{};
  final _waiting = <String, Completer<void>>{};

  /// Every call made, by name.
  final calls = <String>[];

  @override
  final bool replacesAtomically;

  @override
  final bool statIsCurrent;

  /// The system's word that the document changed.
  final told = StreamController<void>.broadcast();

  @override
  Stream<void> changes(DocumentRef ref) => told.stream;

  /// What a provider says instead of the file's own size and time.
  DocumentStat? remembered;

  /// What a provider hands out instead of the file's own bytes.
  String? served;

  /// No network: a read fails.
  bool offline = false;

  /// From now on the next call of [name] waits; the future is done once
  /// one does.
  Future<void> hold(String name) {
    _gates[name] = Completer();
    return (_waiting[name] = Completer()).future;
  }

  void release(String name) => _gates.remove(name)!.complete();

  Future<void> _pass(String name) async {
    calls.add(name);
    final gate = _gates[name];
    if (gate == null) return;
    _waiting.remove(name)?.complete();
    await gate.future;
  }

  @override
  Future<DocumentRef> reopen(DocumentRef ref) => _real.reopen(ref);

  @override
  Future<DocumentStat?> stat(DocumentRef ref) async {
    await _pass('stat');
    return remembered ?? await _real.stat(ref);
  }

  @override
  Future<void> readInto(DocumentRef ref, String localPath) async {
    await _pass('read');
    if (offline) throw DocumentUnreachableException(ref, 'offline');
    await _real.readInto(
      served == null ? ref : DocumentRef(location: served!, name: ref.name),
      localPath,
    );
  }

  @override
  Future<void> replaceFrom(String localPath, DocumentRef ref) async {
    await _pass('write');
    await _real.replaceFrom(localPath, ref);
  }
}
