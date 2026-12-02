import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'format.dart';
import 'name_lines.dart';
import 'pick_field.dart';
import 'text/strings.dart';
import 'theme.dart';

/// A named list of stages: a preset (a work's stage list) or a role
/// (the stages I take on). [name] as shown.
typedef StageSet = ({int id, String name, List<String> stages, bool isDefault});

/// The writes of one kind of [StageSet].
class StageSetWrites {
  const StageSetWrites({
    required this.create,
    required this.rename,
    required this.setStages,
    required this.delete,
    this.makeDefault,
    this.reorder,
    this.onUndo,
  });

  /// The sets in a new order (their ids), after a line is dragged; null:
  /// their order stays.
  final void Function(List<int> ids)? reorder;

  final void Function(String name) create;
  final void Function(int id, String name) rename;
  final void Function(int id, List<String> stages) setStages;
  final void Function(int id) delete;

  /// Marks the one new works use; null: a kind without one (roles).
  final void Function(int id)? makeDefault;

  /// The app's undo, offered after a delete.
  final VoidCallback? onUndo;
}

/// Settings' lists of stages — the presets and the roles, each this one
/// widget: a line a set (its name, how many stages, ★ for the default,
/// rename, delete — the pick lists' [PresetLine]); a tap opens its
/// stages under it, edited a line each ([NameLines]: dragged into
/// order, dropped, added). ＋ in the title makes a new one.
class StageSets extends StatefulWidget {
  const StageSets({
    super.key,
    required this.id,
    required this.title,
    required this.sets,
    required this.writes,
  });

  /// Keys its parts (`<id>-add`, `<id>-line-<set>`, `<id>-star-<set>`;
  /// a set's stages are `item-<id>-<set>-…`).
  final String id;
  final String title;
  final List<StageSet> sets;

  /// Null: read-only.
  final StageSetWrites? writes;

  @override
  State<StageSets> createState() => _StageSetsState();
}

class _StageSetsState extends State<StageSets> {
  int? _open;

  /// A set's stages as just written, drawn ahead of the document's
  /// answer (the lines stay as typed and dragged meanwhile).
  final _ahead = <int, List<String>>{};

  /// The sets' order as just dragged, until the document answers.
  List<int>? _order;

  List<StageSet> get _sets {
    final order = _order;
    if (order == null) return widget.sets;
    final byId = {for (final s in widget.sets) s.id: s};
    return [for (final id in order) ?byId[id]];
  }

  @override
  void didUpdateWidget(StageSets old) {
    super.didUpdateWidget(old);
    if (!identical(old.sets, widget.sets)) _order = null;
    // The document answered for a set: its stages are the answer's.
    final was = {for (final s in old.sets) s.id: s.stages};
    _ahead.removeWhere(
      (id, _) =>
          !widget.sets.any((s) => s.id == id && listEquals(s.stages, was[id])),
    );
  }

  Future<void> _add() async {
    final name = await askName(context, title: widget.title, icon: Icons.add);
    if (name != null && name.trim().isNotEmpty) {
      widget.writes?.create(name.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final w = widget.writes;
    final tools = PresetTools<int>(
      editable: (_) => w != null,
      rename: w?.rename ?? (_, _) {},
      delete: w?.delete ?? (_) {},
      // The default cannot go (another is starred first), nor the last
      // one (유저 2026-12-01).
      inUse: (id) =>
          widget.sets.length < 2 ||
          widget.sets.any((s) => s.id == id && s.isDefault),
      keptWhy: (id) => widget.sets.length < 2 ? S.keptLast.t : S.keptDefault.t,
      onUndo: w?.onUndo,
      extras: w?.makeDefault == null
          ? null
          : (id) {
              final on = widget.sets.any((s) => s.id == id && s.isDefault);
              return [
                IconButton(
                  key: Key('${widget.id}-star-$id'),
                  tooltip: S.forNewWorks.t,
                  isSelected: on,
                  onPressed: on ? null : () => w!.makeDefault!(id),
                  icon: Icon(Icons.star_border, size: 18, color: c.faint),
                  selectedIcon: const Icon(Icons.star, size: 18),
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  padding: EdgeInsets.zero,
                ),
              ];
            },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.title,
                style: TextStyle(fontSize: 12, color: c.muted),
              ),
            ),
            if (w != null)
              IconButton(
                key: Key('${widget.id}-add'),
                tooltip: S.add.t,
                onPressed: _add,
                icon: const Icon(Icons.add, size: 18),
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
                padding: EdgeInsets.zero,
              ),
          ],
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: c.line),
            borderRadius: BorderRadius.circular(8),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: _lines(c, tools),
          ),
        ),
      ],
    );
  }

  /// A line a set, its stages under it while open; dragged by the grip
  /// into a new order where the kind takes one ([StageSetWrites.reorder]).
  Widget _lines(AppColors c, PresetTools<int> tools) {
    final sets = _sets;
    final reorder = widget.writes?.reorder;
    Widget line(int i) {
      final set = sets[i];
      final head = PresetLine<int>(
        key: Key('${widget.id}-line-${set.id}'),
        option: (
          value: set.id,
          title: set.name,
          note: '${(_ahead[set.id] ?? set.stages).length}',
        ),
        current: _open == set.id,
        tools: tools,
        onPick: () => setState(() => _open = _open == set.id ? null : set.id),
        onChanged: () {},
      );
      return Column(
        key: ValueKey(set.id),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (i > 0) Divider(height: 1, color: c.line),
          if (reorder == null)
            head
          else
            Row(
              children: [
                ReorderableDragStartListener(
                  key: Key('${widget.id}-grip-${set.id}'),
                  index: i,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Icon(Icons.drag_indicator, size: 16, color: c.faint),
                  ),
                ),
                Expanded(child: head),
              ],
            ),
          if (_open == set.id)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 8, 8),
              child: _stages(set),
            ),
        ],
      );
    }

    if (reorder == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (var i = 0; i < sets.length; i++) line(i)],
      );
    }
    return ReorderableListView.builder(
      // Inside the settings' scroll: not the screen's primary controller.
      primary: false,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: sets.length,
      itemBuilder: (context, i) => line(i),
      onReorderItem: (from, to) {
        final ids = [for (final s in sets) s.id];
        ids.insert(to, ids.removeAt(from));
        setState(() => _order = ids);
        reorder(ids);
      },
    );
  }

  /// [set]'s stages, a line each; every change is written whole.
  Widget _stages(StageSet set) {
    final w = widget.writes;
    final names = _ahead[set.id] ?? set.stages;
    void write(List<String> next) {
      setState(() => _ahead[set.id] = next);
      w?.setStages(set.id, next);
    }

    return IgnorePointer(
      ignoring: w == null,
      child: NameLines(
        id: '${widget.id}-${set.id}',
        count: names.length,
        nameAt: (i) => names[i],
        nameShown: stageText,
        renameOnLeave: true,
        onRename: (i, v) => write([...names]..[i] = v),
        onAdd: (v) => write([...names, v]),
        onRemove: (i) => write([...names]..removeAt(i)),
        onMove: (from, to) {
          final next = [...names];
          next.insert(to, next.removeAt(from));
          write(next);
        },
      ),
    );
  }
}
