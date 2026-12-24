import '../../../models/document.dart';
import '../catalogue_db.dart';
import '../values.dart';

/// The devices the document is on.
mixin DeviceReads on CatalogueDb {
  /// The devices that saved the document, the latest save first (one row
  /// each, 유저 2026-12-02).
  List<DeviceRow> devices() => [
    for (final r in db.select(
      'SELECT id, name, platform, edited_at, saved_at FROM devices '
      'ORDER BY saved_at DESC, id;',
    ))
      (
        id: r['id'] as String,
        name: r['name'] as String,
        platform: r['platform'] as String,
        editedAt: utcOrNull(r['edited_at']),
        savedAt: utcOf(r['saved_at'] as int),
      ),
  ];
}
