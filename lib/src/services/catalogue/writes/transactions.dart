import 'package:meta/meta.dart';

import '../catalogue_db.dart';

/// The one transaction every catalogue write runs in.
mixin Transactions on CatalogueDb {
  /// Runs [body] — several writes of one user action — as one: all of it
  /// or, when it throws, none; and one step of the undo history. Nested
  /// batches join the outermost.
  T batch<T>(T Function() body) => transaction(body);

  /// [batch] for the pieces: a savepoint, so one write made of others
  /// nests, and the outermost carries what the hooks add.
  @protected
  T transaction<T>(T Function() body) {
    db.execute('SAVEPOINT catalogue;');
    _depth++;
    try {
      final result = body();
      if (_depth == 1) beforeCommit();
      db.execute('RELEASE catalogue;');
      return result;
    } catch (_) {
      db.execute('ROLLBACK TO catalogue;');
      db.execute('RELEASE catalogue;');
      rethrow;
    } finally {
      if (--_depth == 0) transactionEnded();
    }
  }

  int _depth = 0;

  /// What the outermost transaction still writes before it is kept — in
  /// the same undo step, and undone with it when it throws.
  @protected
  @mustCallSuper
  void beforeCommit() {}

  /// After the outermost transaction, kept or not: whatever a piece
  /// remembered about it is let go.
  @protected
  @mustCallSuper
  void transactionEnded() {}
}
