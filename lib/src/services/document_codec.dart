import 'dart:io';
import 'dart:isolate';

import 'package:sqlite3/common.dart';
import 'package:sqlite3/sqlite3.dart';

import '../models/document.dart';
import 'document_rows.dart';
import 'schema.dart';
import 'undo_history.dart';

export 'document_rows.dart' show NotADocumentException, NotADocumentKind;

/// Size and content hash of a written document file.
typedef DocumentContent = ({int size, int hash});

/// Writes the database at [databasePath] as one self-contained document
/// file at [outPath], off the main isolate.
///
/// `VACUUM INTO` reads a consistent snapshot through its own read-only
/// connection, so the writer keeps going; this device's own tables
/// ([localTablePrefix]) are then taken out of the copy. The result is a rollback-journal
/// file (no `-wal`/`-shm` siblings needed to read it) stamped with
/// [documentApplicationId].
Future<DocumentContent> exportDocument(String databasePath, String outPath) =>
    Isolate.run(() => exportDocumentSync(databasePath, outPath));

/// [exportDocument] on the calling isolate.
DocumentContent exportDocumentSync(String databasePath, String outPath) {
  final out = File(outPath);
  if (out.existsSync()) out.deleteSync();
  final source = sqlite3.open(databasePath, mode: OpenMode.readOnly);
  try {
    source.execute('VACUUM INTO ?', [outPath]);
  } finally {
    source.close();
  }
  final doc = sqlite3.open(outPath);
  try {
    // This device's own tables (the change log) stay home.
    final local = localTableNames(doc);
    if (local.isNotEmpty) {
      for (final t in local) {
        doc.execute('DROP TABLE "$t"');
      }
      doc.execute('VACUUM');
    }
    doc
      ..execute('PRAGMA journal_mode = DELETE')
      ..execute('PRAGMA application_id = $documentApplicationId');
  } finally {
    doc.close();
  }
  return (size: out.lengthSync(), hash: hashFileSync(outPath));
}

/// FNV-1a 64 over the file's bytes, read in chunks.
int hashFileSync(String path) {
  final file = File(path).openSync();
  try {
    var hash = fnv1a64Seed;
    while (true) {
      final chunk = file.readSync(1 << 16);
      if (chunk.isEmpty) return hash;
      hash = fnv1a64(chunk, hash);
    }
  } finally {
    file.closeSync();
  }
}

/// [hashFileSync] off the main isolate.
Future<int> hashFile(String path) => Isolate.run(() => hashFileSync(path));

/// Checks that [path] (a copy in the app container — it is modified) is an
/// Anisched document and migrates it to the latest schema, off the main
/// isolate. Throws [NotADocumentException] or [SchemaTooNewException].
Future<void> prepareImport(String path) =>
    Isolate.run(() => prepareImportSync(path));

/// [prepareImport] on the calling isolate.
void prepareImportSync(String path) {
  final file = File(path);
  final size = file.lengthSync();
  final head = <int>[];
  if (size > 0) {
    final raf = file.openSync();
    try {
      head.addAll(raf.readSync(16));
    } finally {
      raf.closeSync();
    }
  }
  checkDocumentHead(path, size, head);
  final Database db;
  try {
    db = sqlite3.open(path, mode: OpenMode.readWrite);
  } on SqliteException catch (e) {
    throw NotADocumentException(
      path,
      e.message,
      kind: NotADocumentKind.damaged,
      size: size,
      head: head,
    );
  }
  try {
    checkAndMigrateDocument(db, path, size: size, head: head);
  } finally {
    db.close();
  }
}

/// Replaces every row of [writer]'s database with the rows of the prepared
/// document at [path] ([prepareImport]), in one transaction.
///
/// The working file is never swapped: connections (the background reader)
/// stay valid and simply see the new rows. Deletes carry a WHERE so SQLite
/// reports each row to update hooks (the reader's staleness guard). Not a
/// step of the undo history, which it empties.
///
/// [newer]: [path] is a later version of the document [writer] holds
/// ([UndoHistory.clear]).
void importDocumentInto(
  CommonDatabase writer,
  String path, {
  bool newer = false,
}) => withoutHistory(
  writer,
  () => _importDocumentInto(writer, path),
  keepSaves: newer,
);

void _importDocumentInto(CommonDatabase writer, String path) {
  writer.execute('ATTACH DATABASE ? AS doc', [path]);
  try {
    expectSameTables(writer, 'doc', path);
    writer.execute('BEGIN IMMEDIATE');
    try {
      replaceRowsFrom(writer, 'doc');
      writer.execute('COMMIT');
    } catch (_) {
      writer.execute('ROLLBACK');
      rethrow;
    }
  } finally {
    writer.execute('DETACH DATABASE doc');
  }
}

/// When the device [deviceId] last saved the document at [path], by the
/// document's own `devices` list; null when it is not in it.
int? savedAtIn(String path, String deviceId) {
  final doc = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    return doc
            .select('SELECT saved_at FROM devices WHERE id = ?;', [deviceId])
            .firstOrNull
            ?.columnAt(0)
        as int?;
  } finally {
    doc.close();
  }
}

/// A fresh, empty document (latest schema, seeded presets and roles) at
/// [path] — what "new" imports.
void createEmptyDocumentSync(String path) {
  final file = File(path);
  if (file.existsSync()) file.deleteSync();
  final db = sqlite3.open(path)
    ..execute('PRAGMA journal_mode = DELETE')
    ..execute('PRAGMA application_id = $documentApplicationId');
  try {
    migrate(db);
  } finally {
    db.close();
  }
}
