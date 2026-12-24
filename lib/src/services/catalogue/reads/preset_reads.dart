import '../../../models/catalogue.dart';
import '../catalogue_db.dart';

/// The stage presets and the roles (담당): named lists of stages.
mixin PresetReads on CatalogueDb {
  /// The stage presets with their stages, the default first, then by
  /// name.
  List<PresetRow> presets() {
    final stages = <int, List<String>>{};
    for (final r in db.select(
      'SELECT preset_id, name FROM stage_preset_items '
      'ORDER BY preset_id, position, id;',
    )) {
      (stages[r['preset_id'] as int] ??= []).add(r['name'] as String);
    }
    return [
      for (final r in db.select(
        'SELECT id, name, seed_key, is_default FROM stage_presets '
        'ORDER BY is_default DESC, name, id;',
      ))
        (
          id: r['id'] as int,
          name: r['name'] as String,
          seedKey: r['seed_key'] as String?,
          isDefault: r['is_default'] == 1,
          stages: stages[r['id'] as int] ?? const [],
        ),
    ];
  }

  /// The id of the default stage preset.
  int defaultPresetId() =>
      db
              .select('SELECT id FROM stage_presets WHERE is_default = 1;')
              .first['id']
          as int;

  /// Role presets in order, each with the stage names it takes on.
  List<RoleRow> roles() {
    final stages = <int, List<String>>{};
    for (final r in db.select(
      'SELECT role_id, stage_name FROM role_stages ORDER BY role_id, position;',
    )) {
      (stages[r['role_id'] as int] ??= []).add(r['stage_name'] as String);
    }
    return [
      for (final r in db.select(
        'SELECT id, name, seed_key FROM roles ORDER BY position, id;',
      ))
        (
          id: r['id'] as int,
          name: r['name'] as String,
          seedKey: r['seed_key'] as String?,
          stages: stages[r['id'] as int] ?? const [],
        ),
    ];
  }
}
