import '../../../models/catalogue.dart';
import '../../../models/number_style.dart';
import '../reads/preset_reads.dart';
import '../reads/work_reads.dart';
import 'stage_writes.dart';
import 'transactions.dart';

/// Clients, works, episodes and parts: made, named, coloured.
mixin WorkWrites on Transactions, WorkReads, PresetReads, StageWrites {
  /// Creates a work whose editable stage list is a copy of [presetId]
  /// (the default preset when null). Later preset edits do not touch it.
  int createWork(String title, {int? clientId, int? presetId, int? color}) =>
      transaction(() {
        db.execute(
          'INSERT INTO works (client_id, title, color, created_at) '
          'VALUES (?, ?, ?, ?);',
          [clientId, title, _opaque(color), nowMs()],
        );
        final workId = db.lastInsertRowId;
        db.execute(
          'INSERT INTO work_stages (work_id, name, position) '
          'SELECT ?, name, position FROM stage_preset_items '
          'WHERE preset_id = ? ORDER BY position;',
          [workId, presetId ?? defaultPresetId()],
        );
        for (final s in stages(workId)) {
          if (defaultStageKind(s.name) == StageKind.item) {
            setStageKind(s.id, StageKind.item);
          }
        }
        return workId;
      });

  void renameWork(int workId, String title) =>
      db.execute('UPDATE works SET title = ? WHERE id = ?;', [title, workId]);

  void setWorkClient(int workId, int? clientId) => db.execute(
    'UPDATE works SET client_id = ? WHERE id = ?;',
    [clientId, workId],
  );

  /// Sets a work's own colour (유저 2026-11-30) — any opaque ARGB; null
  /// clears it, and the work shows its client's colour again.
  void setWorkColor(int workId, int? color) => db.execute(
    'UPDATE works SET color = ? WHERE id = ?;',
    [_opaque(color), workId],
  );

  void setWorkUsesScenes(int workId, bool on) => db.execute(
    'UPDATE works SET scenes = ? WHERE id = ?;',
    [if (on) 1 else 0, workId],
  );

  /// Adds a client.
  int addClient(String name, {int? color}) {
    db.execute('INSERT INTO clients (name, color) VALUES (?, ?);', [
      name,
      _opaque(color),
    ]);
    return db.lastInsertRowId;
  }

  void renameClient(int clientId, String name) =>
      db.execute('UPDATE clients SET name = ? WHERE id = ?;', [name, clientId]);

  /// Sets a client's colour (any opaque ARGB); null goes back to the
  /// default grey.
  void setClientColor(int clientId, int? color) => db.execute(
    'UPDATE clients SET color = ? WHERE id = ?;',
    [_opaque(color), clientId],
  );

  /// [color] when it is an opaque 32-bit ARGB (or null); throws otherwise.
  /// The one rule for every stored colour (works and clients).
  static int? _opaque(int? color) {
    if (color != null && (color < 0xFF000000 || color > 0xFFFFFFFF)) {
      throw ArgumentError.value(color, 'color', 'not an opaque ARGB');
    }
    return color;
  }

  int addEpisode(int workId, String number, {String? title}) {
    final v = _episodeKey(number);
    db.execute(
      'INSERT INTO episodes (work_id, number, sort_key, title) '
      'VALUES (?, ?, ?, ?);',
      [workId, v, naturalSortKey(v), title],
    );
    return db.lastInsertRowId;
  }

  /// Renames an episode (its number keeps sorting naturally) and sets or
  /// clears its title.
  void renameEpisode(int episodeId, String number, {String? title}) {
    final v = _episodeKey(number);
    db.execute(
      'UPDATE episodes SET number = ?, sort_key = ?, title = ? WHERE id = ?;',
      [v, naturalSortKey(v), title, episodeId],
    );
  }

  /// The stored value of an episode number the user typed.
  String _episodeKey(String typed) =>
      storedNumber(typed, settings.episodeStyle);

  /// Adds a part (a bundle of the user's cuts) to an episode. The cut
  /// count may be known before the cuts themselves.
  int addPart(int episodeId, String label, {int? plannedCutCount}) {
    db.execute(
      'INSERT INTO parts (episode_id, label, sort_key, planned_cut_count) '
      'VALUES (?, ?, ?, ?);',
      [episodeId, label, naturalSortKey(label), plannedCutCount],
    );
    return db.lastInsertRowId;
  }

  void renamePart(int partId, String label) => db.execute(
    'UPDATE parts SET label = ?, sort_key = ? WHERE id = ?;',
    [label, naturalSortKey(label), partId],
  );

  /// Sets or clears how many cuts the part is expected to have.
  void setPlannedCutCount(int partId, int? count) => db.execute(
    'UPDATE parts SET planned_cut_count = ? WHERE id = ?;',
    [count, partId],
  );
}
