import 'package:flutter/material.dart';

import '../opens_cards.dart';
import '../../controllers/chart_window.dart';
import '../../controllers/unit_bundles.dart';
import '../frame.dart';
import '../hold_drag.dart';
import '../kept.dart';
import '../palette.dart';
import '../../core/size_class.dart';
import '../../models/progress.dart';
import '../theme.dart';
import '../part_line.dart';
import '../../controllers/selection.dart';
import '../text/strings.dart';

/// One line per part × stage: name, progress and one date signal; a press
/// opens its card ([open], the frame shows it). A bundle's line opens its
/// stages' lines under it instead.
class SheetView extends StatefulWidget {
  const SheetView({
    super.key,
    required this.parts,
    required this.now,
    required this.layout,
    this.dayStartMinutes = 0,
    this.wiring = const UnitWiring(),
    this.onReorder,
    this.open,
  });

  /// The open card; null: the view keeps its own.
  final OpenCard? open;

  /// What the lines are drawn with and act through (the shell's).
  final UnitWiring wiring;

  /// Units to list, as given: filtered, in the user's order.
  final List<PartGroup> parts;

  /// Rows held and dragged take another place; gets the shown keys in their
  /// new order.
  final ValueChanged<List<String>>? onReorder;

  /// The instant deadlines count from.
  final DateTime now;
  final ScreenLayout layout;

  /// When a working day starts (the user's setting).
  final int dayStartMinutes;

  @override
  State<SheetView> createState() => _SheetViewState();
}

class _SheetViewState extends State<SheetView> with OpensCards<SheetView> {
  @override
  OpenCard? get given => widget.open;

  /// Bundles opened into their stages' lines.
  final _expanded = <String>{};
  final _rows = ScrollController();

  @override
  void dispose() {
    _rows.dispose();
    super.dispose();
  }

  /// Everything [b]'s line shows ([Kept]): its cards as the document
  /// handed them back, their signals and clients, whether it is open or
  /// picked, the minute and the screen's language.
  List<Object?> _madeOf(UnitBundle b) {
    final sel = widget.wiring.selection;
    final now = widget.now;
    return [
      for (final g in b.stages) ...[
        g,
        stageColor(g.stageName),
        widget.wiring.signals[g.key],
        widget.wiring.clientOf?.call(g),
        opened.value == g.key,
        sel?.of(g),
      ],
      _expanded.contains(b.key),
      sel == null,
      widget.wiring.onDue == null,
      DateTime(now.year, now.month, now.day, now.hour, now.minute),
      widget.dayStartMinutes,
      appLang.value,
    ];
  }

  /// [p]'s line; [bundle]'s, with its stages under it when open. [row]: the
  /// list's item, carried by its line to another place; null for a
  /// bundle's stage.
  Widget _unit(PartGroup p, {UnitBundle? bundle, int? row}) {
    final sel = widget.wiring.selection;
    final whole = bundle?.together ?? p;
    final open = bundle == null
        ? opened.value == p.key
        : _expanded.contains(bundle.key);
    final line = PartLine(
      group: p,
      bundle: bundle,
      client: widget.wiring.clientOf?.call(p),
      now: widget.now,
      dayStartMinutes: widget.dayStartMinutes,
      expanded: open,
      selected: open,
      signals: widget.wiring.signals[p.key],
      picked: sel?.of(whole) ?? Picked.none,
      onDue: widget.wiring.onDue == null
          ? null
          : (d) => widget.wiring.onDue!(p, d),
      onTap: () {
        if (sel != null && (sel.picking || pickKeyHeld)) {
          sel.toggleGroup(whole);
        } else if (bundle == null) {
          opened.toggle(p.key);
        } else {
          setState(() {
            if (!_expanded.remove(bundle.key)) _expanded.add(bundle.key);
          });
        }
      },
    );
    final carried = row == null || widget.onReorder == null
        ? line
        : HoldDragRow(index: row, child: line);
    if (!open || bundle == null) return carried;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        carried,
        for (final s in bundle.stages)
          Padding(padding: const EdgeInsets.only(left: 16), child: _unit(s)),
      ],
    );
  }

  /// How far down the open card's line is; null: none is in the list.
  double? _openTop(List<UnitBundle> bundles) {
    var lines = 0;
    for (final b in bundles) {
      if (b.single) {
        if (b.lead.key == opened.value) return lines * PartLine.height;
        lines++;
        continue;
      }
      lines++;
      if (!_expanded.contains(b.key)) continue;
      for (final s in b.stages) {
        if (s.key == opened.value) return lines * PartLine.height;
        lines++;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final bundles = bundleUnits(widget.parts);
    return ColoredBox(
      color: AppColors.of(context).panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PartHeader(),
          Expanded(
            child: RowInSight(
              top: _openTop(bundles),
              extent: PartLine.height,
              controller: _rows,
              under: PillArea.room(context),
              child: ListenableBuilder(
                listenable: widget.wiring.selection ?? const _Never(),
                builder: (context, _) => _list(bundles, (context, i) {
                  final b = bundles[i];
                  return Kept(
                    key: ValueKey(b.key),
                    of: [..._madeOf(b), i],
                    builder: (_) => b.single
                        ? _unit(b.lead, row: i)
                        : _unit(b.lead, bundle: b, row: i),
                  );
                }),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(List<UnitBundle> parts, IndexedWidgetBuilder item) {
    final reorder = widget.onReorder;
    if (reorder == null) {
      return ListView.builder(
        key: const Key('sheet-rows'),
        controller: _rows,
        padding: EdgeInsets.only(bottom: PillArea.room(context)),
        itemCount: parts.length,
        itemBuilder: item,
      );
    }
    return ReorderableListView.builder(
      key: const Key('sheet-rows'),
      scrollController: _rows,
      padding: EdgeInsets.only(bottom: PillArea.room(context)),
      buildDefaultDragHandles: false,
      itemCount: parts.length,
      itemBuilder: item,
      onReorderItem: (from, to) {
        // A bundle moves all its stages together.
        final moved = [...parts];
        moved.insert(to, moved.removeAt(from));
        reorder([
          for (final b in moved)
            for (final s in b.stages) s.key,
        ]);
      },
    );
  }
}

/// A listenable that never fires, for views used without a selection.
class _Never implements Listenable {
  const _Never();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
