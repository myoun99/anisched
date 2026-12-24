import 'dart:async';

import 'package:flutter/material.dart';

import '../models/catalogue_rows.dart';
import '../services/catalogue_reader.dart';
import 'format.dart';
import 'palette.dart';
import 'pick_field.dart';
import 'plan_actions.dart';
import 'text/strings.dart';

/// A kind of what is registered as a list: its lines matching the typed
/// words, and what can be done to one.
typedef CatalogueList<T> = ({
  Future<List<PickOption<T>>> Function(String query) search,
  PresetTools<T>? tools,
});

/// What the document has registered — clients, works, a work's episodes,
/// an episode's parts — as lists: searched, and their lines renamed,
/// coloured and deleted, in one place for the register screen's pickers,
/// the card's names and the 「회사와 작품」 window.
class CatalogueLists {
  CatalogueLists(this.act, {required this.changed});

  final PlanActions act;

  /// Something shown may have changed: a colour, a name.
  final VoidCallback changed;

  CatalogueReader? get _reader => act.data.reader;

  /// What the lists last showed, for their tools: colours, whether a line
  /// is used, an episode's subtitle (kept when renumbered), a part's id.
  final _clientColors = <int, int?>{};
  final _workColors = <int, int?>{};
  final _used = <(CatalogueKind, int), bool>{};
  final _episodeTitles = <int, String?>{};
  final _parts = <String, int>{};

  Color swatch(int id) =>
      clientColorOf(id, _clientColors[id] ?? act.data.clients[id]?.color);

  void colorClient(int id, Color color) {
    _clientColors[id] = color.toARGB32();
    act.setClientColor(id, color.toARGB32());
    changed();
  }

  void _colorWork(int id, Color? color) {
    _workColors[id] = color?.toARGB32();
    act.setWorkColor(id, color?.toARGB32());
    changed();
  }

  bool _inUse(CatalogueKind kind, int id) => _used[(kind, id)] ?? true;

  /// One kind's tools: a rename or delete is written, then told ([after]:
  /// the new name; null: deleted).
  PresetTools<T>? _tools<T>({
    required bool Function(T value) inUse,
    required void Function(T value, String name) rename,
    required void Function(T value) delete,
    required void Function(T value, String? name)? after,
    Color? Function(T value)? colorOf,
    void Function(T value, Color color)? recolor,
    void Function(T value)? uncolor,
    bool Function(T value)? editable,
    List<Widget> Function(T value)? extras,
  }) {
    if (!act.data.writable) return null;
    return PresetTools<T>(
      inUse: inUse,
      rename: (v, name) {
        rename(v, name);
        after?.call(v, name);
        changed();
      },
      delete: (v) {
        delete(v);
        after?.call(v, null);
        changed();
      },
      colorOf: colorOf,
      recolor: recolor,
      uncolor: uncolor,
      editable: editable,
      extras: extras,
      onUndo: act.undo,
    );
  }

  CatalogueList<int> clients({void Function(int id, String? name)? after}) => (
    search: (q) async {
      final rows = await _reader?.searchClients(q) ?? const [];
      for (final x in rows) {
        _clientColors[x.id] = x.color;
        _used[(CatalogueKind.client, x.id)] = x.inUse;
      }
      return [for (final x in rows) (value: x.id, title: x.name, note: null)];
    },
    tools: _tools<int>(
      inUse: (id) => _inUse(CatalogueKind.client, id),
      rename: act.renameClient,
      delete: act.deleteClient,
      after: after,
      colorOf: swatch,
      recolor: colorClient,
    ),
  );

  /// [of]: one client's alone. [context] opens a work's stages, which
  /// tell [staged].
  CatalogueList<int> works(
    BuildContext context, {
    int? of,
    void Function(int id, String? name)? after,
    void Function(int id)? staged,
  }) => (
    search: (q) async {
      final rows = await _reader?.searchWorks(q, clientId: of) ?? const [];
      for (final x in rows) {
        _used[(CatalogueKind.work, x.id)] = x.inUse;
        _workColors[x.id] = x.color;
      }
      return [for (final x in rows) (value: x.id, title: x.title, note: null)];
    },
    tools: _tools<int>(
      inUse: (id) => _inUse(CatalogueKind.work, id),
      rename: act.renameWork,
      delete: act.deleteWork,
      after: after,
      // A work's own colour (유저 2026-11-30), or none: it then shows its
      // client's.
      colorOf: (id) => ownColor(_workColors[id]),
      recolor: _colorWork,
      uncolor: (id) => _colorWork(id, null),
      // ⚙: the work's own stage list (유저 2026-12-01).
      extras: (id) => [
        IconButton(
          key: Key('work-settings-$id'),
          tooltip: S.workStages.t,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 32, height: 32),
          padding: EdgeInsets.zero,
          icon: const Icon(Icons.settings_outlined, size: 18),
          onPressed: () => unawaited(
            act.editStages(context, id, after: () => staged?.call(id)),
          ),
        ),
      ],
    ),
  );

  CatalogueList<int> episodes(
    int work, {
    void Function(int id, String? name)? after,
  }) => (
    search: (q) async {
      final rows = await _reader?.searchEpisodes(work, q) ?? const [];
      for (final x in rows) {
        _used[(CatalogueKind.episode, x.id)] = x.inUse;
        _episodeTitles[x.id] = x.title;
      }
      return [
        for (final x in rows) (value: x.id, title: x.number, note: x.title),
      ];
    },
    tools: _tools<int>(
      inUse: (id) => _inUse(CatalogueKind.episode, id),
      // The number changes; the subtitle stays.
      rename: (id, name) =>
          act.renameEpisode(id, name, title: _episodeTitles[id]),
      delete: act.deleteEpisode,
      after: (id, name) =>
          after?.call(id, name == null ? null : episodeShown(name)),
    ),
  );

  /// Parts by their labels; [none] adds a line for no part (「—」, '').
  CatalogueList<String> parts(
    int episode, {
    bool none = false,
    void Function(String label, String? name)? after,
  }) => (
    search: (q) async {
      final rows = await _reader?.parts(episode) ?? const [];
      for (final x in rows) {
        _parts[x.label] = x.id;
        _used[(CatalogueKind.part, x.id)] = x.inUse;
      }
      return [
        if (none) (value: '', title: '—', note: null),
        for (final x in rows)
          if (x.label.contains(q))
            (value: x.label, title: x.label, note: '${x.cutCount}'),
      ];
    },
    tools: _tools<String>(
      // 「—」 (no part) and a typed new one are not saved parts.
      editable: _parts.containsKey,
      inUse: (label) => switch (_parts[label]) {
        final id? => _inUse(CatalogueKind.part, id),
        null => true,
      },
      rename: (label, name) => act.renamePart(_parts[label]!, name),
      delete: (label) => act.deletePart(_parts[label]!),
      after: after,
    ),
  );
}
