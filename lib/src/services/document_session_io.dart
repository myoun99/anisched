import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:sqlite3/common.dart';

import '../core/clock.dart';
import '../models/document.dart';
import 'document_codec.dart';
import 'document_files.dart';
import 'document_merge.dart';
import 'document_rows.dart';
import 'document_session.dart';
import 'last_written.dart';
import 'recovery_snapshots.dart';
import 'undo_history.dart';

/// The one owner of "which document is this, and is it saved".
///
/// The working database stays in the app container; the document file is
/// written whole ([exportDocument] → [DocumentFiles.replaceFrom]) and read
/// whole ([DocumentFiles.readInto] → [importDocumentInto]). Edits are seen
/// through the writer's update hook and saved [autosaveDelay] after the
/// last one; [flush] saves now (app going to background or closing).
/// Untitled = no document bound: the working database is the only copy
/// until [saveAs].
///
/// Jobs run one at a time in call order — but the user does not wait for
/// them: a job hands the thread back at every `await`, and what is typed
/// there is as good as any other edit. So a job that puts other rows in
/// place looks for unsaved work after its last `await`, and replaces them
/// without another; [_replaceRows], the one way to do it, keeps what one
/// overlooked. And a job still waiting when the user leaves the screen
/// starts nothing more ([_left]).
///
/// Lives below the UI: no widgets.
class DocumentSession implements DocumentSessionBase {
  DocumentSession._(
    this._writer,
    this.workingPath,
    this.folder,
    this._files,
    this._clock,
    this.autosaveDelay,
    this.snapshots,
    this._deviceGiven,
    this.watchEvery,
  );

  /// Loads the session state kept in [folder] (the app container), clears
  /// leftovers from the last run and drops snapshots older than 30 days.
  static Future<DocumentSession> open({
    required CommonDatabase writer,
    required String workingPath,
    required String folder,
    required DocumentFiles files,
    Clock clock = systemClock,
    Duration autosaveDelay = const Duration(seconds: 3),
    DeviceIdentity? device,
    Duration? watchEvery,
  }) async {
    final session = DocumentSession._(
      writer,
      workingPath,
      folder,
      files,
      clock,
      autosaveDelay,
      RecoverySnapshots(_join(folder, 'recovery'), clock: clock),
      device,
      watchEvery,
    );
    session._load();
    final staging = Directory(session._stagingFolder);
    if (staging.existsSync()) staging.deleteSync(recursive: true);
    staging.createSync(recursive: true);
    session.snapshots.collectGarbage();
    final ref = session._ref;
    if (ref != null) {
      try {
        session._ref = await files.reopen(ref);
        session._persist();
      } on DocumentUnreachableException {
        // Kept bound: [resume] reports it, the user decides.
      }
    }
    session
      .._syncLog()
      .._watchRemote()
      .._writes = documentUpdates(writer).listen((_) => session._onWrite());
    if (session._dirty && session._ref != null) session._scheduleAutosave();
    return session;
  }

  final CommonDatabase _writer;

  /// The working database file in the app container.
  final String workingPath;

  /// The app container folder holding state, staging and snapshots.
  final String folder;

  final DocumentFiles _files;
  final Clock _clock;

  /// How long after the last edit an autosave runs.
  final Duration autosaveDelay;

  @override
  final RecoverySnapshots snapshots;

  /// The copy of what each document was last written with.
  late final _lastWritten = LastWritten(_join(folder, 'last-written'));

  final DeviceIdentity? _deviceGiven;

  /// A lasting random id for this device, made once ([_load]).
  String? _deviceId;

  /// This device, as the document's `devices` list names it.
  DeviceIdentity get device =>
      _deviceGiven ??
      (
        id: _deviceId ??= _newDeviceId(),
        name: Platform.localHostname,
        platform: Platform.operatingSystem,
      );

  static String _newDeviceId() {
    final random = Random.secure();
    return [
      for (var i = 0; i < 16; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  /// How often the bound document is checked for another device's changes
  /// while the app is in front (유저 2026-12-02: not only on coming back);
  /// null: only then. Stops when the app leaves the screen ([flush]),
  /// starts again when it is back ([resume]).
  final Duration? watchEvery;

  Timer? _watch;

  void _watchRemote() {
    _stopWatching();
    final every = watchEvery;
    final ref = _ref;
    if (every == null || ref == null || _left) return;
    _watch = Timer.periodic(every, (_) => _lookAgain(glance: true));
    _told = _files
        .changes(ref)
        .listen((_) => _onTold(), onError: (Object _) {});
  }

  void _stopWatching() {
    _watch?.cancel();
    _watch = null;
    _toldTimer?.cancel();
    _toldTimer = null;
    unawaited(_told?.cancel());
    _told = null;
  }

  void _lookAgain({bool glance = false}) {
    // One at a time: a slow place must not line them up.
    if (_checking) return;
    _checking = true;
    unawaited(
      _serial(() => _check(glance: glance)).whenComplete(() {
        _checking = false;
        _sinceCheck.reset();
      }),
    );
  }

  /// The system says the document changed ([DocumentFiles.changes]).
  StreamSubscription<void>? _told;
  Timer? _toldTimer;
  final _sinceCheck = Stopwatch()..start();

  /// Looks soon: several words about one save are one look, and a provider
  /// that speaks up at every read does not keep the app reading.
  void _onTold() {
    if (_left || _toldTimer != null) return;
    final rest = const Duration(seconds: 3) - _sinceCheck.elapsed;
    const soon = Duration(milliseconds: 300);
    _toldTimer = Timer(rest > soon ? rest : soon, () {
      _toldTimer = null;
      // Said while a look was under way: that one may have missed it.
      _checking ? _onTold() : _lookAgain();
    });
  }

  /// A check of [_watch]'s is waiting or running.
  bool _checking = false;

  /// The app is off the screen ([flush]) or the session closed: until
  /// [resume], nothing begins by itself — no check, no reading in, and
  /// where a document is not replaced at once, no autosave.
  bool _left = false;

  /// The change log keeps what the bound document lacks; untitled, only
  /// what undo needs.
  void _syncLog() => UndoHistory.of(_writer)?.syncing = _ref != null;

  DocumentRef? _ref;
  DocumentFingerprint? _fingerprint;
  bool _dirty = false;
  List<RecentDocument> _recents = const [];
  Object? _lastSaveError;

  int _edits = 0;

  /// The [_edits] the newest snapshot of the working rows holds.
  int? _keptEdits;
  int _mismatches = 0;
  bool _importing = false;
  int _staged = 0;
  Timer? _timer;
  StreamSubscription<SqliteUpdate>? _writes;
  Future<void> _tail = Future.value();
  final _changes = StreamController<DocumentChange>.broadcast(sync: true);

  /// The bound document, or null while untitled.
  @override
  DocumentRef? get document => _ref;

  /// The document as last written or read by this device.
  DocumentFingerprint? get fingerprint => _fingerprint;

  /// The working database has edits the document does not have yet.
  @override
  bool get dirty => _dirty;

  /// Recently opened or saved documents, newest first.
  @override
  List<RecentDocument> get recents => _recents;

  /// Why the last autosave failed, cleared by the next successful save.
  @override
  Object? get lastSaveError => _lastSaveError;

  @override
  Stream<DocumentChange> get changes => _changes.stream;

  String get _statePath => _join(folder, 'document.json');
  String get _stagingFolder => _join(folder, 'staging');

  String _stagingPath(String tag) => _join(
    _stagingFolder,
    '${_clock().microsecondsSinceEpoch}-${_staged++}-$tag.$documentExtension',
  );

  // ---- edits and autosave ----

  void _onWrite() {
    if (_importing) return;
    _edits++;
    if (!_dirty) {
      _dirty = true;
      // Outside the update hook, which must not be held up.
      scheduleMicrotask(() {
        _persist();
        _emit(DocumentChange.state);
      });
    }
    _scheduleAutosave();
  }

  /// Runs [write], whose changes to the working rows are not the user's:
  /// the document does not become unsaved by them.
  void _notAnEdit(void Function() write) {
    _importing = true;
    try {
      write();
    } finally {
      _importing = false;
    }
  }

  /// Whether an autosave may write now: always where the document is
  /// replaced at once; elsewhere only in front ([flush]).
  bool get _mayAutosave => !_closed && (!_left || _files.replacesAtomically);

  bool _closed = false;

  void _scheduleAutosave() {
    if (_ref == null || !_mayAutosave) return;
    _timer?.cancel();
    _timer = Timer(autosaveDelay, () {
      _timer = null;
      unawaited(
        _save(unless: () => !_mayAutosave).catchError((Object e) {
          _lastSaveError = e;
          _emit(DocumentChange.state);
        }),
      );
    });
  }

  /// The app is leaving the screen or closing. Where the document is
  /// replaced atomically, saves now. Elsewhere (Android) it does not touch
  /// the document — a kill while the provider holds it open cuts it to
  /// nothing — the work is safe in the local database (its unsaved state
  /// kept on disk) and saved when the app is back ([resume]) or next
  /// started.
  @override
  Future<void> flush() {
    _left = true;
    _timer?.cancel();
    _timer = null;
    _stopWatching();
    if (!_files.replacesAtomically) {
      _persist();
      return _tail;
    }
    return save();
  }

  // ---- writing ----

  /// Writes the working database to the bound document when dirty.
  /// No-op while untitled ([saveAs] picks the place).
  @override
  Future<void> save({bool force = false}) => _save(force: force);

  /// [save], but for one that waited until [unless] says it is too late.
  Future<void> _save({bool force = false, bool Function()? unless}) =>
      _serial(() async {
        if (unless?.call() ?? false) return;
        // Now, not after the autosave delay: the pending autosave has nothing
        // left to do.
        _timer?.cancel();
        _timer = null;
        final ref = _ref;
        if (ref == null || !(_dirty || force)) return;
        await _writeInPlace(ref, unless: unless);
      });

  /// Writes to [ref] (a place the user just picked) and binds to it.
  /// "Save" of an untitled document is this too.
  @override
  Future<void> saveAs(DocumentRef ref) async {
    await saveAsPlaced((staged, _) async {
      await _files.replaceFrom(staged, ref);
      return ref;
    }, name: ref.name);
  }

  /// Save As where the platform picks the place only once the file exists
  /// (iOS export picker, Android create-document, the macOS save panel
  /// that must mint its bookmark after the write): the finished document
  /// is staged under [name] and [place] puts it somewhere and answers
  /// where, or null when the user backed out. Answers whether it was
  /// saved; on true the session is bound to the new place.
  @override
  Future<bool> saveAsPlaced(DocumentPlacer place, {required String name}) =>
      _serial(() async {
        final ref = await _writeTo(place, name: name);
        if (ref == null) return false;
        _ref = ref;
        _syncLog();
        _watchRemote();
        _recents = touchRecent(_recents, ref, _clock());
        _persist();
        _emit(DocumentChange.state);
        // Edited while the place was picked, with nowhere to save to yet.
        if (_dirty) _scheduleAutosave();
        return true;
      });

  /// Writes the working database and hands it to [place]; null when
  /// [place] declined (nothing changed).
  ///
  /// The bytes are first kept as the document's copy of the last write
  /// (before an in-place write to [pinTo]; after a Save As placed them),
  /// and the written size is checked: a document of another size stays
  /// unsaved and is written again ([DocumentWriteMismatchException]).
  Future<DocumentRef?> _writeTo(
    DocumentPlacer place, {
    String? name,
    String? pinTo,
  }) async {
    final editsAtStart = _edits;
    final log = UndoHistory.of(_writer);
    final upTo = log?.lastSeq;
    int? savedAt;
    if (log != null && upTo != null) {
      // The rows' stamps and this device's row.
      _notAnEdit(
        () => savedAt = log.stamp(upTo: upTo, device: device, now: _clock()),
      );
    }
    final folder = Directory(_stagingPath('out'))..createSync();
    final out = _join(folder.path, documentFileName(name ?? 'Untitled'));
    final DocumentRef? ref;
    try {
      final content = await exportDocument(workingPath, out);
      if (pinTo != null) _lastWritten.keep(out, pinTo, content);
      // Placing may move the staged file: keep the copy first.
      final copy = pinTo == null ? '$out.keep' : null;
      if (copy != null) File(out).copySync(copy);
      ref = await place(out, documentFileName(name ?? 'Untitled'));
      if (ref == null) return null;
      if (copy != null) _lastWritten.keep(copy, ref.location, content);
      var stat = await _files.stat(ref);
      if (stat != null && stat.size != content.size) {
        // A provider may report the old size for a moment.
        await Future<void>.delayed(const Duration(milliseconds: 500));
        stat = await _files.stat(ref);
      }
      if (stat != null && stat.size != content.size) {
        throw DocumentWriteMismatchException(ref, content.size, stat.size);
      }
      _lastWritten.note(ref.location, content, pending: false);
      _mismatches = 0;
      _fingerprint = DocumentFingerprint(
        size: content.size,
        hash: content.hash,
        modifiedMs: stat?.modifiedMs,
      );
    } catch (e) {
      _lastSaveError = e;
      if (e is DocumentWriteMismatchException && _mismatches++ < 2) {
        _scheduleAutosave();
      }
      _emit(DocumentChange.state);
      rethrow;
    } finally {
      try {
        folder.deleteSync(recursive: true);
      } on FileSystemException {
        // Staging is cleared at the next start.
      }
    }
    _lastSaveError = null;
    if (log != null && upTo != null) log.markSynced(upTo, savedAt: savedAt);
    if (_edits == editsAtStart) {
      _dirty = false;
    } else {
      _scheduleAutosave(); // edited while saving
    }
    _persist();
    _emit(DocumentChange.state);
    return ref;
  }

  /// Writes to the bound [ref] in place — after another device's newer
  /// version, if there is one, came in under this device's changes
  /// ([_takeTheirs]): a write never overwrites what it has not seen.
  /// Nothing is written once [unless] says so.
  Future<void> _writeInPlace(DocumentRef ref, {bool Function()? unless}) async {
    switch (await _takeTheirs(ref, unless: unless)) {
      case RemoteReloaded(): // nothing of ours
      case RemoteSame(): // [unless]: theirs is there, not taken
        return;
      case _:
    }
    await _writeTo(
      (staged, _) async {
        if (unless?.call() ?? false) return null;
        await _files.replaceFrom(staged, ref);
        return ref;
      },
      name: ref.name,
      pinTo: ref.location,
    );
  }

  // ---- a document cut short, put right (유저 2026-11-28) ----

  /// When [ref] is empty, or cut short while this device was writing it,
  /// writes the kept copy back. Answers whether it did.
  Future<bool> _repair(DocumentRef ref, DocumentStat? stat) async {
    final pin = _lastWritten.of(ref.location);
    if (pin == null || stat == null) return false;
    if (stat.size != 0) {
      // Cut short while this device wrote it — unless it reads as a whole
      // document (another device saved since): then it is theirs.
      if (!pin.pending || stat.size == pin.size) return false;
      final _Fetched seen;
      try {
        seen = await _fetch(ref);
      } on Object {
        return false;
      }
      try {
        await prepareImport(seen.path);
        return false;
      } on NotADocumentException {
        // Broken: put it right below.
      } finally {
        _delete(seen.path);
      }
    }
    if (_left) return false;
    await _files.replaceFrom(pin.path, ref);
    final after = await _files.stat(ref);
    _lastWritten.note(ref.location, (
      size: pin.size,
      hash: pin.hash,
    ), pending: after?.size != pin.size);
    if (after?.size != pin.size) return false;
    _fingerprint = DocumentFingerprint(
      size: pin.size,
      hash: pin.hash,
      modifiedMs: after!.modifiedMs,
    );
    _persist();
    return true;
  }

  @override
  bool hasLastWritten(DocumentRef ref) => _lastWritten.of(ref.location) != null;

  @override
  Future<bool> restoreLastWritten(DocumentRef ref) async {
    final pin = _lastWritten.of(ref.location);
    if (pin == null) return false;
    await _serial(() => _files.replaceFrom(pin.path, ref));
    await openDocument(ref);
    return true;
  }

  // ---- reading ----

  /// Opens the document at [ref] into the working database. Unsaved work is
  /// saved to the current document first, or kept as a snapshot when it
  /// cannot be. Throws [DocumentUnreachableException],
  /// [NotADocumentException] or `SchemaTooNewException`; then nothing
  /// changed.
  @override
  Future<void> openDocument(DocumentRef ref) => _serial(() async {
    final DocumentRef reopened;
    final _Fetched incoming;
    try {
      reopened = await _files.reopen(ref);
      incoming = await _fetch(reopened);
    } on DocumentUnreachableException {
      _recents = markNeedsReconnect(_recents, ref);
      _persist();
      _emit(DocumentChange.state);
      rethrow;
    }
    try {
      await prepareImport(incoming.path);
      final known = _fingerprint;
      await _keepUnsavedWork();
      if (_ref?.location == reopened.location &&
          !_dirty &&
          !identical(known, _fingerprint)) {
        // The open document again, and its unsaved work was just saved to
        // it: [incoming] is from before that.
        _bindClean(reopened, _fingerprint!);
        return;
      }
      if (_ref?.location == reopened.location && !_dirty) {
        // As on coming back: its saves that are not in there stay.
        final again = _stagingPath('again');
        File(incoming.path).copySync(again);
        await _bringIn(reopened, (
          path: again,
          fingerprint: incoming.fingerprint,
        ));
        if (_dirty) _scheduleAutosave();
        return;
      }
      _replaceContent(incoming.path);
    } finally {
      _delete(incoming.path);
    }
    _bindClean(reopened, incoming.fingerprint);
  });

  /// Checks the bound document after the app comes back (or right after
  /// launch) and reloads it when another device changed it and nothing
  /// local is unsaved.
  @override
  Future<RemoteCheck> resume() {
    // Now, not when its turn comes: by then the app may have left again.
    _left = _closed;
    if (_watch == null) _watchRemote();
    return _serial(_check);
  }

  /// [resume]'s check, and [_watch]'s. Once the app has left the screen it
  /// stops where it is, the rows untouched, and answers as if nothing had
  /// changed: the next [resume] looks again.
  Future<RemoteCheck> _check({bool glance = false}) async {
    final ref = _ref;
    if (ref == null) return const RemoteUnbound();
    if (_left) return const RemoteSame();
    final DocumentStat? stat;
    try {
      stat = await _files.stat(ref);
    } on Object catch (e) {
      return RemoteUnreachable(e);
    }
    if (stat == null) return const RemoteMissing();
    try {
      if (await _repair(ref, stat)) {
        _emit(DocumentChange.state);
        if (_dirty) _scheduleAutosave();
        return const RemoteRepaired();
      }
    } on Object catch (e) {
      return RemoteUnreachable(e);
    }
    if (_left) return const RemoteSame();
    // Back on screen with work not yet written (flush did not write).
    if (_dirty) _scheduleAutosave();
    try {
      final incoming = await _news(ref, stat, glance: glance);
      if (incoming == null) return const RemoteSame();
      final check = await _bringIn(ref, incoming, unless: () => _left);
      if (check is! RemoteReloaded) _scheduleAutosave();
      return check;
    } on Object catch (e) {
      return RemoteUnreachable(e);
    }
  }

  /// The document when it is not what this device last read or wrote, else
  /// null: the one answer to 「did another device save」, for a look and
  /// before a write alike.
  ///
  /// A [stat] that differs is news to read. One that is the same proves
  /// nothing: a provider tells what it remembers, and two saves in one
  /// second can be of one size. So the content is asked for — which is
  /// also what makes a provider go and look; only a [glance] (every so
  /// often, in front) leaves it at the stat where that is current
  /// ([DocumentFiles.statIsCurrent]). When the asking fails or takes long
  /// (offline), nothing is known to have changed.
  Future<_Fetched?> _news(
    DocumentRef ref,
    DocumentStat stat, {
    bool glance = false,
  }) async {
    final known = _fingerprint;
    final differs = known == null || !known.sameStat(stat);
    if (!differs && glance && _files.statIsCurrent) return null;
    final _Fetched incoming;
    try {
      incoming = await _fetchWithin(
        ref,
        Duration(
          seconds: differs
              ? 60
              : _left
              ? 2
              : 10,
        ),
      );
    } on Object {
      if (differs) rethrow;
      return null;
    }
    if (_onlyTouched(incoming)) return null;
    if (!differs && _seen.contains(incoming.fingerprint.hash)) {
      // The provider hands out a version from before this device's own
      // save, still on its way up: not news.
      _delete(incoming.path);
      return null;
    }
    return incoming;
  }

  /// The read given up on that has not come back yet, by how long ago it
  /// went out.
  Stopwatch? _out;

  /// [_fetch], given up after [limit]: a place that does not answer must
  /// not hold up what waits in line. One that comes in later is not waited
  /// for, but is a word that there may be news. Meanwhile no other is sent
  /// after it, for two minutes at the most.
  Future<_Fetched> _fetchWithin(DocumentRef ref, Duration limit) async {
    if (_out case final out? when out.elapsed < const Duration(minutes: 2)) {
      throw TimeoutException('The last read has not come back.');
    }
    _out = null;
    final read = _fetch(ref);
    try {
      return await read.timeout(limit);
    } on TimeoutException {
      final out = _out = Stopwatch()..start();
      unawaited(
        read
            .then<void>((late) {
              _delete(late.path);
              _onTold();
            }, onError: (Object _) {})
            .whenComplete(() {
              if (identical(_out, out)) _out = null;
            }),
      );
      rethrow;
    }
  }

  /// Whether [incoming] is what this device last read or wrote, only with
  /// a new time (a sync service rewrote it). Then the time is noted and
  /// [incoming] is gone.
  bool _onlyTouched(_Fetched incoming) {
    final known = _fingerprint;
    final fresh = incoming.fingerprint;
    if (known == null || known.size != fresh.size || known.hash != fresh.hash) {
      return false;
    }
    _delete(incoming.path);
    if (known.modifiedMs != fresh.modifiedMs) {
      _fingerprint = known.withModified(fresh.modifiedMs);
      _persist();
    }
    return true;
  }

  /// [incoming] is another device's newer version of [ref]. With nothing
  /// unsaved here it is read in; with this device's changes logged, those
  /// — and those of its saves the newer version lacks
  /// ([UndoHistory.missedBy]) — are merged onto it ([rebaseOnto]) — both versions as they were kept
  /// as snapshots first; with unsaved work that is not changes (a snapshot
  /// put back) this version stays and theirs is kept. The caller saves
  /// what is unsaved. Consumes [incoming]. Leaves everything as it is when
  /// [unless] says so once it is ready.
  Future<RemoteCheck> _bringIn(
    DocumentRef ref,
    _Fetched incoming, {
    bool Function()? unless,
  }) async {
    final work = _stagingPath('theirs');
    try {
      // As it came, for the snapshot; a copy is brought up to date.
      File(incoming.path).copySync(work);
      await prepareImport(work);
      if (unless?.call() ?? false) return const RemoteSame();
      // What is unsaved is asked only now: an edit made while theirs was
      // being read and checked is this device's change like any other.
      final log = UndoHistory.of(_writer);
      // What this device saved and theirs does not have (they saved at the
      // same moment, or it is from before that save) is unsaved again.
      log?.missedBy(savedAtIn(work, device.id));
      if (!_dirty && (log == null || log.unsynced().isEmpty)) {
        _replaceContent(work, newer: true);
        _bindClean(ref, incoming.fingerprint);
        _emit(DocumentChange.merged);
        return const RemoteReloaded();
      }
      if (log == null || log.unsynced().isEmpty) {
        return RemoteKeptLocal(
          snapshots.keep(incoming.path, SnapshotReason.overwritten),
        );
      }
      final theirs = snapshots.keep(incoming.path, SnapshotReason.mergedIn);
      var mine = await _snapshotOfAll(SnapshotReason.beforeMerge);
      if (_unkept) mine = _snapshotNow(SnapshotReason.beforeMerge);
      _replaceRows(
        () => rebaseOnto(_writer, remotePath: work, localPath: mine.path),
      );
      // Theirs is what this device's changes now sit on.
      _fingerprint = incoming.fingerprint;
      _edits++;
      _dirty = true;
      _persist();
      _emit(DocumentChange.content);
      _emit(DocumentChange.merged);
      return RemoteMerged(theirs);
    } finally {
      _delete(work);
      _delete(incoming.path);
    }
  }

  /// A snapshot of the working rows as they are when it is done: one an
  /// edit overtook is taken again, at once.
  Future<RecoverySnapshot> _snapshotOfAll(SnapshotReason reason) async {
    final at = _edits;
    final snapshot = await snapshots.takeOf(workingPath, reason);
    if (_edits != at) {
      _delete(snapshot.path);
      return _snapshotNow(reason);
    }
    _keptEdits = at;
    return snapshot;
  }

  RecoverySnapshot _snapshotNow(SnapshotReason reason) {
    final snapshot = snapshots.takeNow(workingPath, reason);
    _keptEdits = _edits;
    return snapshot;
  }

  /// Before writing over [ref]: when another device changed it since this
  /// device last read or wrote it, its version comes in first
  /// ([_bringIn]). Answers what happened, null when nothing had changed.
  Future<RemoteCheck?> _takeTheirs(
    DocumentRef ref, {
    bool Function()? unless,
  }) async {
    final known = _fingerprint;
    if (known == null) return null;
    final stat = await _files.stat(ref);
    if (stat == null) return null;
    final incoming = await _news(ref, stat);
    if (incoming == null) return null;
    return _bringIn(ref, incoming, unless: unless);
  }

  /// Starts a new untitled document (empty catalogue, seeded presets).
  @override
  Future<void> startUntitled() => _serial(() async {
    final empty = _stagingPath('new');
    try {
      createEmptyDocumentSync(empty);
      await _keepUnsavedWork();
      _replaceContent(empty);
    } finally {
      _delete(empty);
    }
    _ref = null;
    _syncLog();
    _watchRemote();
    _fingerprint = null;
    _dirty = false;
    _persist();
    _emit(DocumentChange.state);
  });

  /// Puts a recovery snapshot's content into the working database. It is
  /// an edit: the bound document gets it at the next save.
  @override
  Future<void> restoreSnapshot(String snapshotPath) => _serial(() async {
    final copy = _stagingPath('restore');
    File(snapshotPath).copySync(copy);
    try {
      await prepareImport(copy);
      if (_dirty) await _snapshotOfAll(SnapshotReason.beforeReplace);
      // Put back over every save so far, not from before them: no device
      // is to bring its own in again.
      final saves = _writer.select('SELECT * FROM main.devices;');
      _replaceContent(copy);
      _notAnEdit(() => putRows(_writer, 'devices', saves));
    } finally {
      _delete(copy);
    }
    _edits++;
    _dirty = true;
    _persist();
    _emit(DocumentChange.state);
    _scheduleAutosave();
  });

  /// Drops [ref] from the recent list.
  @override
  void forgetRecent(DocumentRef ref) {
    _recents = [
      for (final r in _recents)
        if (r.ref != ref) r,
    ];
    _persist();
    _emit(DocumentChange.state);
  }

  @override
  Future<bool> needsReconnect(DocumentRef ref) async {
    bool lost;
    try {
      lost = await _files.stat(await _files.reopen(ref)) == null;
    } on Object {
      lost = true;
    }
    final before = _recents;
    _recents = lost
        ? markNeedsReconnect(_recents, ref)
        : [
            for (final r in _recents)
              if (r.ref.location == ref.location && r.needsReconnect)
                (ref: r.ref, openedAt: r.openedAt, needsReconnect: false)
              else
                r,
          ];
    if (!_sameFlags(before, _recents)) {
      _persist();
      _emit(DocumentChange.state);
    }
    return lost;
  }

  static bool _sameFlags(List<RecentDocument> a, List<RecentDocument> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i].needsReconnect != b[i].needsReconnect) return false;
    }
    return true;
  }

  Future<_Fetched> _fetch(DocumentRef ref) async {
    final path = _stagingPath('in');
    try {
      await _files.readInto(ref, path);
      final stat = await _files.stat(ref);
      final size = File(path).lengthSync();
      final hash = await hashFile(path);
      return (
        path: path,
        fingerprint: DocumentFingerprint(
          size: size,
          hash: hash,
          modifiedMs: stat != null && stat.size == size
              ? stat.modifiedMs
              : null,
        ),
      );
    } catch (_) {
      _delete(path);
      rethrow;
    }
  }

  /// Before the working rows are replaced: save them where they belong, or
  /// keep them as a snapshot when that is not possible. Afterwards nothing
  /// is unsaved but what is in that snapshot — as long as the caller
  /// replaces them without another `await`.
  Future<void> _keepUnsavedWork() async {
    final ref = _ref;
    if (ref != null) {
      try {
        // Again for what was typed during it, while there is any.
        for (var i = 0; i < 3 && _dirty; i++) {
          await _writeInPlace(ref);
        }
      } on Object {
        // Falls through to the snapshot.
      }
    }
    if (_dirty) await _snapshotOfAll(SnapshotReason.beforeReplace);
  }

  /// Edits that are neither in the document nor in a snapshot.
  bool get _unkept => _dirty && _keptEdits != _edits;

  /// The one way the working rows give way to others ([write]): what the
  /// caller has not kept by now is kept here, before they do.
  void _replaceRows(void Function() write) {
    if (_unkept) _snapshotNow(SnapshotReason.beforeReplace);
    _notAnEdit(write);
  }

  void _replaceContent(String path, {bool newer = false}) {
    _timer?.cancel();
    _timer = null;
    _replaceRows(() => importDocumentInto(_writer, path, newer: newer));
    _emit(DocumentChange.content);
  }

  void _bindClean(DocumentRef ref, DocumentFingerprint fingerprint) {
    final rebound = _ref != ref;
    _ref = ref;
    _syncLog();
    if (rebound) _watchRemote();
    _fingerprint = fingerprint;
    _dirty = false;
    _lastSaveError = null;
    _recents = touchRecent(_recents, ref, _clock());
    _persist();
    _emit(DocumentChange.state);
  }

  // ---- plumbing ----

  Future<T> _serial<T>(Future<T> Function() job) {
    final next = _tail.then((_) => job());
    _tail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  void _emit(DocumentChange change) {
    if (!_changes.isClosed) _changes.add(change);
  }

  /// Stops listening and autosaving. Call [flush] first to save.
  @override
  Future<void> close() async {
    _left = _closed = true;
    _timer?.cancel();
    _timer = null;
    _stopWatching();
    await _writes?.cancel();
    await _tail;
    await _changes.close();
  }

  void _load() {
    final file = File(_statePath);
    if (!file.existsSync()) return;
    final Object? json;
    try {
      json = jsonDecode(file.readAsStringSync());
    } on FormatException {
      return;
    }
    if (json is! Map) return;
    _ref = DocumentRef.fromJson(json['document']);
    _fingerprint = DocumentFingerprint.fromJson(json['fingerprint']);
    _dirty = json['dirty'] == true;
    if (json['seen'] case final List<Object?> seen) {
      _seen.addAll(seen.whereType<int>());
    }
    _noteSeen();
    if (json['deviceId'] case final String id) _deviceId = id;
    final recents = json['recents'];
    _recents = [
      if (recents is List)
        for (final Object? r in recents)
          if (r case {'ref': final Object? json, 'openedAt': final int ms})
            if (DocumentRef.fromJson(json) case final ref?)
              (
                ref: ref,
                openedAt: DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
                needsReconnect: r['needsReconnect'] == true,
              ),
    ];
  }

  /// The contents this device last read or wrote, oldest first.
  final _seen = <int>[];

  void _noteSeen() {
    final hash = _fingerprint?.hash;
    if (hash == null || (_seen.isNotEmpty && _seen.last == hash)) return;
    _seen
      ..remove(hash)
      ..add(hash);
    if (_seen.length > 32) _seen.removeAt(0);
  }

  void _persist() {
    _noteSeen();
    final json = jsonEncode({
      'document': _ref?.toJson(),
      'fingerprint': _fingerprint?.toJson(),
      'dirty': _dirty,
      'seen': _seen,
      if (_deviceId != null) 'deviceId': _deviceId,
      'recents': [
        for (final r in _recents)
          {
            'ref': r.ref.toJson(),
            'openedAt': r.openedAt.millisecondsSinceEpoch,
            if (r.needsReconnect) 'needsReconnect': true,
          },
      ],
    });
    final temp = File('$_statePath.tmp');
    temp.writeAsStringSync(json, flush: true);
    temp.renameSync(_statePath);
  }

  static void _delete(String path) {
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } on FileSystemException {
      // Staging is cleared at the next start.
    }
  }
}

/// A document read into staging, and what it was.
typedef _Fetched = ({String path, DocumentFingerprint fingerprint});

String _join(String a, String b) => '$a${Platform.pathSeparator}$b';
