import 'package:meta/meta.dart';
import 'package:sqlite3/common.dart';

import '../../core/clock.dart';
import '../settings_store.dart';
import '../undo_history.dart';
import 'values.dart';

/// What every piece of the catalogue stands on: the document's database,
/// its settings and the clock. Holds no table of its own.
///
/// A piece is a mixin in a file of its own under `reads/` or `writes/`.
/// It names the pieces it asks in its `on` clause, so the compiler keeps
/// it to those, and it can be put together with only those in a test.
/// `test/architecture/catalogue_pieces_test.dart` holds the whole map.
abstract class CatalogueDb {
  CatalogueDb(this.db, {this.clock = systemClock})
    : settings = SettingsStore(db);

  final CommonDatabase db;

  final SettingsStore settings;

  /// Source of "now"; injectable for tests.
  final Clock clock;

  /// Now, as the document stores an instant.
  @protected
  int nowMs() => msOf(clock());

  /// A stamp of the document as this connection has written it: the same
  /// number, nothing written since (rows changed so far — every write
  /// moves it on, undo and a document opened included). For a view that
  /// keeps what it read and reads again only when this moves. What the
  /// undo history tidies in its own tables after a write is not the
  /// document's, and leaves it: nothing here reads those tables.
  int get revision =>
      (db.select('SELECT total_changes() AS n;').first['n'] as int) -
      (UndoHistory.of(db)?.ownChanges ?? 0);
}
