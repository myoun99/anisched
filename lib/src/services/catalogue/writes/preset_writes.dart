import '../reads/preset_reads.dart';
import 'transactions.dart';

/// The stage presets and the roles (담당).
mixin PresetWrites on Transactions, PresetReads {
  /// Adds a preset with [stages] in order, and returns its id.
  int createPreset(String name, List<String> stages) => transaction(() {
    db.execute('INSERT INTO stage_presets (name) VALUES (?);', [name]);
    final id = db.lastInsertRowId;
    setPresetStages(id, stages);
    return id;
  });

  /// The user's own name: the seeded preset keeps it as typed from now on.
  void renamePreset(int presetId, String name) => db.execute(
    'UPDATE stage_presets SET name = ?, seed_key = NULL WHERE id = ?;',
    [name, presetId],
  );

  /// Replaces the preset's stages with [names], in order.
  void setPresetStages(int presetId, List<String> names) => transaction(() {
    db.execute('DELETE FROM stage_preset_items WHERE preset_id = ?;', [
      presetId,
    ]);
    for (var i = 0; i < names.length; i++) {
      db.execute(
        'INSERT INTO stage_preset_items (preset_id, name, position) '
        'VALUES (?, ?, ?);',
        [presetId, names[i], i],
      );
    }
  });

  /// Makes [presetId] the one preset new works use when none is chosen.
  void setDefaultPreset(int presetId) => transaction(() {
    db
      ..execute('UPDATE stage_presets SET is_default = 0 WHERE is_default = 1;')
      ..execute('UPDATE stage_presets SET is_default = 1 WHERE id = ?;', [
        presetId,
      ]);
    if (db.updatedRows != 1) {
      throw ArgumentError.value(presetId, 'presetId', 'no such preset');
    }
  });

  /// Deletes a preset. Works made from it keep their stages. The default
  /// preset cannot be deleted; make another the default first.
  void deletePreset(int presetId) => transaction(() {
    final rows = db.select(
      'SELECT is_default FROM stage_presets WHERE id = ?;',
      [presetId],
    );
    if (rows.isEmpty) return;
    if (rows.first['is_default'] == 1) {
      throw StateError('The default stage preset cannot be deleted.');
    }
    db
      ..execute('DELETE FROM stage_preset_items WHERE preset_id = ?;', [
        presetId,
      ])
      ..execute('DELETE FROM stage_presets WHERE id = ?;', [presetId]);
  });

  /// Adds a role at the end and returns its id.
  int createRole(String name, List<String> stageNames) => transaction(() {
    db.execute(
      'INSERT INTO roles (name, position) '
      'VALUES (?, (SELECT COALESCE(MAX(position), -1) + 1 FROM roles));',
      [name],
    );
    final id = db.lastInsertRowId;
    setRoleStages(id, stageNames);
    return id;
  });

  /// The user's own name: a seeded role keeps it as typed from now on.
  void renameRole(int roleId, String name) => db.execute(
    'UPDATE roles SET name = ?, seed_key = NULL WHERE id = ?;',
    [name, roleId],
  );

  /// Replaces a role's stage names, in order.
  void setRoleStages(int roleId, List<String> stageNames) => transaction(() {
    db.execute('DELETE FROM role_stages WHERE role_id = ?;', [roleId]);
    final names = stageNames.toSet().toList();
    for (var i = 0; i < names.length; i++) {
      db.execute(
        'INSERT INTO role_stages (role_id, stage_name, position) '
        'VALUES (?, ?, ?);',
        [roleId, names[i], i],
      );
    }
  });

  /// Puts the roles in the order of [roleIds] — every role, once each.
  void reorderRoles(List<int> roleIds) => transaction(() {
    final all = {for (final r in db.select('SELECT id FROM roles;')) r['id']};
    if (roleIds.length != all.length || !all.containsAll(roleIds)) {
      throw ArgumentError('Give every role exactly once.');
    }
    for (var i = 0; i < roleIds.length; i++) {
      db.execute('UPDATE roles SET position = ? WHERE id = ?;', [
        i,
        roleIds[i],
      ]);
    }
  });

  /// Deletes a role. The last one cannot go (유저 2026-12-01: the
  /// registration screen's stages come from the roles).
  void deleteRole(int roleId) => transaction(() {
    final rows = db.select('SELECT id FROM roles;');
    if (!rows.any((r) => r['id'] == roleId)) return;
    if (rows.length == 1) throw StateError('The last role cannot be deleted.');
    db
      ..execute('DELETE FROM role_stages WHERE role_id = ?;', [roleId])
      ..execute('DELETE FROM roles WHERE id = ?;', [roleId]);
  });
}
