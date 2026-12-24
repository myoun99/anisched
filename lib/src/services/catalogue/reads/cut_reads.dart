import 'package:meta/meta.dart';
import 'package:sqlite3/common.dart';

import '../../../models/cut_numbers.dart';
import '../../../models/number_style.dart';
import '../../../models/progress.dart';
import '../catalogue_db.dart';

/// Cuts and named items, and how a number the user types is stored and
/// shown.
mixin CutReads on CatalogueDb {
  // Cut and episode numbers are stored as values and shown in the
  // document's styles (models/number_style.dart): `C012A` is stored as
  // `12A` and reads `C012A` — or `0012A` once the style changes.

  /// The stored value of a cut number the user typed.
  String cutKey(String typed) => cutKeys()(typed);

  /// [cutKey] for many names: the cut style is read once, not once a
  /// name (a registration grid asks for hundreds at every keystroke).
  String Function(String typed) cutKeys() {
    final style = settings.cutStyle;
    return (typed) => storedNumber(typed, style);
  }

  /// The stored value of a scene the user typed (`S1` → `1`), null for
  /// none — see [storedScene].
  String? sceneKey(String? typed) => storedScene(typed);

  /// How cut and episode numbers are written (document settings,
  /// [SettingsStore.cutStyle] and [SettingsStore.episodeStyle]).
  ({NumberStyle cut, NumberStyle episode}) numberStyles() =>
      (cut: settings.cutStyle, episode: settings.episodeStyle);

  /// An episode's cuts in number order — live ones, plus archived ones
  /// (taken-out numbers, to restore on the grid) with [includeArchived].
  /// Cuts of an archived part are left out.
  List<CutRow> cuts(int episodeId, {bool includeArchived = false}) {
    final labels = sharedLabels();
    final style = settings.cutStyle;
    return [
      for (final r in db.select(
        'SELECT c.id, c.number, c.scene, c.length_ms, c.part_id, c.shared_with, '
        'c.archived_at IS NOT NULL AS archived FROM cuts c '
        'LEFT JOIN parts p ON p.id = c.part_id '
        'WHERE c.episode_id = ? AND (? OR c.archived_at IS NULL) '
        'AND (p.id IS NULL OR p.archived_at IS NULL) ORDER BY c.sort_key, c.id;',
        [episodeId, if (includeArchived) 1 else 0],
      ))
        _cutRow(r, labels, style),
    ];
  }

  static CutRow _cutRow(Row r, Map<int, String> labels, NumberStyle style) {
    final id = r['id'] as int;
    final archived = r['archived'] == 1;
    final head = archived
        ? null
        : (r['shared_with'] as int?) ?? (labels.containsKey(id) ? id : null);
    return (
      id: id,
      number: shownNumber(r['number'] as String, style),
      scene: r['scene'] as String?,
      lengthMs: r['length_ms'] as int?,
      partId: r['part_id'] as int?,
      sharedHeadCutId: head,
      sharedLabel: head == null ? null : labels[head],
      archived: archived,
    );
  }

  /// The stage names each of [cutIds] already has live work in — any
  /// status, handed off too (유저 2026-11-29: a cut takes another stage's
  /// work, never the same stage twice).
  Map<int, Set<String>> cutStageNames(Iterable<int> cutIds) {
    final ids = cutIds.toList();
    final out = <int, Set<String>>{for (final id in ids) id: <String>{}};
    if (ids.isEmpty) return out;
    for (final r in db.select(
      'SELECT t.cut_id, s.name FROM live_tasks t '
      'JOIN work_stages s ON s.id = t.stage_id '
      'WHERE t.cut_id IN (${List.filled(ids.length, '?').join(', ')});',
      ids,
    )) {
      out[r['cut_id'] as int]!.add(r['name'] as String);
    }
    return out;
  }

  /// Each live shared group's label (`C012-014`), by its first cut.
  @protected
  Map<int, String> sharedLabels() {
    final style = settings.cutStyle;
    final byGroup = <int, List<String>>{};
    for (final r in db.select('''
SELECT number, scene, COALESCE(shared_with, id) AS g FROM cuts
WHERE archived_at IS NULL AND (shared_with IS NOT NULL
  OR id IN (SELECT shared_with FROM cuts WHERE shared_with IS NOT NULL))
ORDER BY sort_key, id;''')) {
      (byGroup[r['g'] as int] ??= []).add(
        cutShown(r['scene'] as String?, r['number'] as String, style),
      );
    }
    return {
      for (final e in byGroup.entries)
        if (e.value.length > 1)
          e.key: sharedCutNumber(e.value.first, e.value.last),
    };
  }

  /// The live items of an episode × stage, in order, and whether each
  /// already has live work in that stage.
  List<({int id, String label, bool hasWork})> items(
    int episodeId,
    int stageId,
  ) => [
    for (final r in db.select(
      'SELECT i.id, i.label, EXISTS (SELECT 1 FROM live_tasks t '
      'WHERE t.item_id = i.id AND t.stage_id = i.stage_id) AS work '
      'FROM items i WHERE i.episode_id = ? AND i.stage_id = ? '
      'AND i.archived_at IS NULL ORDER BY i.sort_key, i.id;',
      [episodeId, stageId],
    ))
      (
        id: r['id'] as int,
        label: r['label'] as String,
        hasWork: r['work'] == 1,
      ),
  ];
}
