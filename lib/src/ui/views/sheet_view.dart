import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../controllers/unit_bundles.dart';
import '../frame.dart';
import '../kept.dart';
import '../palette.dart';
import '../../core/size_class.dart';
import '../../models/progress.dart';
import '../theme.dart';
import '../part_line.dart';
import '../../controllers/selection.dart';
import '../text/strings.dart';

/// One line per part × stage: name, progress and one date signal. Everything
/// else (dates, plan, pace, time, cuts) opens under the line on demand.
class SheetView extends StatefulWidget {
  const SheetView({
    super.key,
    required this.parts,
    required this.now,
    required this.layout,
    this.dayStartMinutes = 0,
    this.wiring = const UnitWiring(),
    this.onReorder,
    this.reveal,
  });

  /// A unit to bring forward (the dashboard's 「go to the card」): its
  /// line opens and scrolls into sight.
  final ValueListenable<String?>? reveal;

  /// What the lines and their opened details act through (the shell's).
  final UnitWiring wiring;

  /// Units to list, as given: filtered, in the user's order.
  final List<PartGroup> parts;

  /// Turns on the rows' drag grips; gets the shown keys in their new order.
  final ValueChanged<List<String>>? onReorder;

  /// The instant deadlines count from.
  final DateTime now;
  final ScreenLayout layout;

  /// When a working day starts (the user's setting).
  final int dayStartMinutes;

  @override
  State<SheetView> createState() => _SheetViewState();
}

class _SheetViewState extends State<SheetView> {
  /// Which lines are open and which was tapped last; a toggle rebuilds
  /// the lines it touches only, not the whole list.
  final _lines = _LineState();
  final _rows = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.reveal?.addListener(_onReveal);
  }

  @override
  void dispose() {
    widget.reveal?.removeListener(_onReveal);
    _rows.dispose();
    _lines.dispose();
    super.dispose();
  }

  void _onReveal() {
    final key = widget.reveal?.value;
    if (key == null) return;
    final bundles = bundleUnits(widget.parts);
    final i = bundles.indexWhere(
      (b) => b.key == key || b.stages.any((g) => g.key == key),
    );
    if (i < 0) return;
    final line = bundles[i].key;
    if (!_lines.expanded.contains(line)) _lines.toggle(line);
    // Closed lines above are one height; scroll there once laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_rows.hasClients) return;
      final p = _rows.position;
      _rows.jumpTo((i * 52.0).clamp(0, p.maxScrollExtent));
    });
  }

  void _toggle(String key) => _lines.toggle(key);

  /// Everything [b]'s line shows ([Kept]): its cards as the document
  /// handed them back, their signals and clients, whether it is tapped
  /// or picked, the minute and the screen's language. An open line also
  /// shows its details, which read more: built every time.
  List<Object?> _madeOf(UnitBundle b) {
    final sel = widget.wiring.selection;
    final keys = [b.key, for (final g in b.stages) g.key];
    final now = widget.now;
    return [
      if (keys.any(_lines.expanded.contains)) Kept.always(),
      for (final g in b.stages) ...[
        g,
        stageColor(g.stageName),
        widget.wiring.signals[g.key],
        widget.wiring.clientOf?.call(g),
      ],
      keys.contains(_lines.selected),
      sel?.of(b.together),
      sel == null,
      widget.wiring.onDue == null,
      DateTime(now.year, now.month, now.day, now.hour, now.minute),
      widget.dayStartMinutes,
      appLang.value,
    ];
  }

  /// One unit's line, and its details when open.
  Widget _unit(PartGroup p, {UnitBundle? bundle}) {
    final sel = widget.wiring.selection;
    final key = bundle?.key ?? p.key;
    final open = _lines.expanded.contains(key);
    final whole = bundle?.together ?? p;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PartLine(
          group: p,
          bundle: bundle,
          client: widget.wiring.clientOf?.call(p),
          now: widget.now,
          dayStartMinutes: widget.dayStartMinutes,
          expanded: open,
          selected: _lines.selected == key,
          signals: widget.wiring.signals[p.key],
          picked: sel?.of(whole) ?? Picked.none,
          onDue: widget.wiring.onDue == null
              ? null
              : (d) => widget.wiring.onDue!(p, d),
          onLongPress: sel == null ? null : () => sel.toggleGroup(whole),
          onTap: () => sel != null && sel.picking
              ? sel.toggleGroup(whole)
              : _toggle(key),
        ),
        if (open && bundle == null) widget.wiring.details(p),
        // An open bundle lists its stages, each opening on its own.
        if (open && bundle != null)
          for (final s in bundle.stages)
            Padding(padding: const EdgeInsets.only(left: 16), child: _unit(s)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final bundles = bundleUnits(widget.parts);
    return ColoredBox(
      color: c.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PartHeader(),
          Expanded(
            child: ListenableBuilder(
              listenable: widget.wiring.selection ?? const _Never(),
              builder: (context, _) => _list(bundles, (context, i) {
                final b = bundles[i];
                final body = _LineItem(
                  key: ValueKey(b.key),
                  lines: _lines,
                  keys: {b.key, for (final g in b.stages) g.key},
                  build: () => Kept(
                    of: _madeOf(b),
                    builder: (_) =>
                        b.single ? _unit(b.lead) : _unit(b.lead, bundle: b),
                  ),
                );
                if (widget.onReorder == null) return body;
                return Row(
                  key: ValueKey(b.key),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ReorderableDragStartListener(
                      index: i,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: SizedBox(
                          key: Key('grip-${b.key}'),
                          width: 22,
                          height: 52,
                          child: Icon(
                            Icons.drag_indicator,
                            size: 16,
                            color: c.faint,
                          ),
                        ),
                      ),
                    ),
                    Expanded(child: body),
                  ],
                );
              }),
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

/// Open lines and the last tapped one, telling which lines changed.
class _LineState extends ChangeNotifier {
  final expanded = <String>{};
  String? selected;

  /// The lines the last change touched.
  Set<String> changed = const {};

  void toggle(String key) {
    changed = {key, ?selected};
    selected = key;
    if (!expanded.remove(key)) expanded.add(key);
    notifyListeners();
  }
}

/// One item of the list, rebuilt by itself when a toggle touches one of
/// its [keys] (its line, or a bundle's stage lines).
class _LineItem extends StatefulWidget {
  const _LineItem({
    super.key,
    required this.lines,
    required this.keys,
    required this.build,
  });

  final _LineState lines;
  final Set<String> keys;
  final Widget Function() build;

  @override
  State<_LineItem> createState() => _LineItemState();
}

class _LineItemState extends State<_LineItem> {
  @override
  void initState() {
    super.initState();
    widget.lines.addListener(_changed);
  }

  @override
  void didUpdateWidget(_LineItem old) {
    super.didUpdateWidget(old);
    if (old.lines != widget.lines) {
      old.lines.removeListener(_changed);
      widget.lines.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.lines.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (widget.lines.changed.any(widget.keys.contains)) setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.build();
}

/// A listenable that never fires, for views used without a selection.
class _Never implements Listenable {
  const _Never();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
