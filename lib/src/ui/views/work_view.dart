import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/size_class.dart';
import '../../services/device_settings.dart';
import '../../models/lanes.dart';
import '../../models/progress.dart';
import '../format.dart';
import '../theme.dart';
import '../instant.dart';
import '../widgets.dart';
import '../text/strings.dart';
import 'card_tray.dart';
import 'chart.dart';
import '../palette.dart';
import '../fit_text.dart';
import '../part_line.dart';

/// The user's own work periods laid out on parallel lanes (「라인 1 · 2」).
/// Bars past the lane count go to red 「넘침」 rows. A long press picks a
/// bar up to drop it on another lane (it stays pinned there); its ends
/// move the work's start and end. A tap opens the work in a panel beside
/// the board (under it in portrait).
class WorkView extends StatefulWidget {
  const WorkView({
    super.key,
    required this.lanes,
    required this.parts,
    required this.now,
    required this.layout,
    this.days = const ChartDays(),
    this.onPin,
    this.onClearPins,
    this.onPlan,
    this.onDropCard,
    this.onSpan,
    this.laneNames = const [],
    this.onAddLane,
    this.onEditLane,
    this.wiring,
    this.onRulerPress,
    this.onRulerEvent,
    this.toolbar,
  });

  /// The shell's tools for this chart (the shared filter), after the
  /// tray's button.
  final List<Widget>? toolbar;

  /// What a tapped bar's opened work acts through (the shell's); null
  /// keeps bars closed.
  final UnitWiring? wiring;

  /// The user's lane names (null = the number).
  final List<String?> laneNames;

  /// Adds a lane at the bottom (the header's +).
  final VoidCallback? onAddLane;

  /// A lane's edit window answered: a new name (blank = number), or
  /// removal.
  final void Function(int lane, {String? name, bool remove})? onEditLane;

  /// The data lane's layout (basis: work); null while loading.
  final LaneLayout? lanes;

  /// The units the shared filter shows, by group key: the bars drawn and
  /// their labels.
  final Map<String, PartGroup> parts;
  final DateTime now;
  final ScreenLayout layout;

  /// Rest weekdays, days off and holidays for the background.
  final ChartDays days;

  final void Function(String groupKey, int lane)? onPin;
  final VoidCallback? onClearPins;

  /// Saves a dragged work start and end (local days).
  final void Function(PartGroup group, DateTime start, DateTime end)? onPlan;

  /// A tray card dropped on [lane]'s day: a stretch of work for it there,
  /// [start] to [end]; null leaves the tray out.
  final void Function(PartGroup group, int lane, DateTime start, DateTime end)?
  onDropCard;

  /// A plan span's bar given new dates (유저 2026-11-29: a card has several
  /// spans, each its own bar): its id, start and end.
  final void Function(int span, DateTime start, DateTime end)? onSpan;

  /// The date ruler's long press (a new event of no episode: a day off,
  /// a note) and its events' taps.
  final ValueChanged<DateTime>? onRulerPress;
  final ValueChanged<EventRow>? onRulerEvent;

  @override
  State<WorkView> createState() => _WorkViewState();
}

class _WorkViewState extends State<WorkView> {
  /// The work whose bar was tapped open.
  String? _open;

  /// The card tray shows (its tool toggles it).
  bool _tray = false;

  /// Opens [key]'s details (another bar's switch over).
  void _show(String key) => setState(() => _open = key);

  void _close() => setState(() => _open = null);

  PartGroup? get _openGroup => _open == null ? null : widget.parts[_open];

  /// The running view's days; only the board's date parts follow it.
  late final _window = RunningWindow(widget.now, widget.layout.size);

  @override
  void didUpdateWidget(WorkView old) {
    super.didUpdateWidget(old);
    _window.update(widget.now, widget.layout.size);
  }

  @override
  void dispose() {
    _window.dispose();
    super.dispose();
  }

  double get _labelWidth => switch (widget.layout.size) {
    SizeClass.wide => 100,
    SizeClass.medium => 90,
    SizeClass.narrow => 64,
  };

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final lanes = widget.lanes;
    final rowCount = lanes == null
        ? 0
        : (lanes.usedLanes > lanes.lanes ? lanes.usedLanes : lanes.lanes);
    return ColoredBox(
      color: c.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The tools in one row at the right, wrapped onto a second
          // when they do not fit — in both views, on every screen
          // (유저 2026-11-29); the card tray opens right under them.
          ValueListenableBuilder<ChartPeriod>(
            valueListenable: chartPeriod,
            builder: (context, span, _) => ViewToolbar(
              basis: _basis,
              children: _tools(lanes, band: span != ChartPeriod.running),
            ),
          ),
          if (_trayShown) _trayBar(),
          Expanded(
            child: _withSide(
              context,
              ValueListenableBuilder<ChartPeriod>(
                valueListenable: chartPeriod,
                builder: (context, span, _) => lanes == null
                    ? const SizedBox.shrink()
                    : span != ChartPeriod.running
                    ? PeriodStack(
                        labelWidth: _labelWidth,
                        span: span,
                        current: widget.now,
                        first: span == ChartPeriod.year
                            ? DateTime(widget.now.year - 1)
                            : DateTime(widget.now.year, widget.now.month - 1),
                        last: _lastMonth(lanes),
                        band: (context, w) =>
                            _board(context, FixedWindow(w), lanes, [
                              for (var r = 0; r < rowCount; r++)
                                if (_laneIn(lanes, r, w)) r,
                            ], band: span),
                      )
                    : ValueListenableBuilder<int>(
                        valueListenable: _window.shown,
                        builder: (context, shown, board) => ChartViewport(
                          days: shown,
                          labelWidth: _labelWidth,
                          child: board!,
                        ),
                        child: _board(context, _window, lanes, [
                          for (var r = 0; r < rowCount; r++) r,
                        ]),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  bool get _trayShown => _tray && widget.onDropCard != null;

  Widget _trayBar() => CardTray(
    groups: widget.parts.values.toList(),
    clientOf: widget.wiring?.clientOf,
  );

  /// The day of [window] under [global] on a lane row [box] (its first
  /// [_labelWidth] the lane's name), the view's part day [slide] in.
  DateTime? _dayUnder(
    RenderBox box,
    Offset global,
    ChartWindow window,
    double slide,
  ) {
    final x = box.globalToLocal(global).dx - _labelWidth;
    final dw = (box.size.width - _labelWidth) / window.shown;
    if (x < 0 || dw <= 0) return null;
    return window.dayAt((x / dw + slide).floor());
  }

  /// Lane [lane]'s row as a drop place for tray cards: where the card
  /// would land shows on the board's preview layer while it hovers.
  Widget _trayTarget(
    int lane,
    ValueListenable<ChartWindow> window,
    bool month,
    Widget child,
  ) {
    final drop = widget.onDropCard;
    if (drop == null) return child;
    (DateTime, DateTime) span(PartGroup g, DateTime start) {
      final pace = widget.wiring?.paces[g.stageName]?.overall.perDay;
      final days = dropDays(g, pace);
      return (start, start.add(Duration(days: days - 1)));
    }

    return Builder(
      builder: (context) {
        double slide() => month ? 0 : _window.slide.value;
        void show(DragTargetDetails<TrayCard> d) {
          final preview = ChartBoard.previewOf(context);
          final box = context.findRenderObject() as RenderBox?;
          if (preview == null || box == null) return;
          final w = window.value;
          final day = _dayUnder(box, d.offset, w, slide());
          if (day == null) {
            preview.value = null;
            return;
          }
          final (a, b) = span(d.data.group, day);
          final dw = (box.size.width - _labelWidth) / w.shown;
          final left = _labelWidth + (w.indexOf(a) - slide()) * dw;
          final origin = box.localToGlobal(Offset(left, ChartBoard.barTop));
          preview.value = ChartDrag(
            origin &
                Size((b.difference(a).inDays + 1) * dw, ChartBoard.barHeight),
            stageColor(d.data.group.stageName),
          );
        }

        void clear() => ChartBoard.previewOf(context)?.value = null;
        return DragTarget<TrayCard>(
          key: Key('tray-lane-$lane'),
          onMove: show,
          onLeave: (_) => clear(),
          onAcceptWithDetails: (d) {
            clear();
            final box = context.findRenderObject() as RenderBox?;
            if (box == null) return;
            final day = _dayUnder(box, d.offset, window.value, slide());
            if (day == null) return;
            final (a, b) = span(d.data.group, day);
            drop(d.data.group, lane, a, b);
          },
          builder: (context, candidates, _) => child,
        );
      },
    );
  }

  /// One board of the lanes [rows] over [window]: the running view's,
  /// or one month's in the month view.
  Widget _board(
    BuildContext context,
    ValueListenable<ChartWindow> window,
    LaneLayout lanes,
    List<int> rows, {
    ChartPeriod? band,
  }) {
    final month = band != null;
    final c = AppColors.of(context);
    final red = Theme.of(context).colorScheme.error;
    return ChartBoard(
      window: window,
      onDayTap: widget.onRulerPress,
      onDayEvent: widget.onRulerEvent,
      today: widget.now,
      days: widget.days,
      labelWidth: _labelWidth,
      rowCount: rows.length,
      shrinkWrap: month,
      // A band names its month or year in the corner, not in the ruler.
      ruler: band == null
          ? rulerRows[RulerTab.work]
          : PeriodRuler(rulerRows[RulerTab.work]!, band),
      corner: band == null
          ? null
          : PeriodCorner(
              start: window.value.start,
              span: band,
              rows: rulerRows[RulerTab.work]!,
            ),
      label: (context, i) => _laneLabel(context, lanes, rows[i]),
      // Bars never share days in a lane: one that would goes to the
      // overflow rows ([layoutLanes]).
      // The bars of the cards the shared filter shows ([parts]).
      bars: (context, i, window) => [
        for (final s in lanes.spans)
          if (lanes.laneOf[s.key] == rows[i] &&
              widget.parts.containsKey(s.group))
            _bar(s, window, lanes, red),
      ],
      rowTint: (i) =>
          rows[i] >= lanes.lanes ? red.withValues(alpha: 0.06) : null,
      rowWrap: (i, child) => _trayTarget(
        rows[i],
        window,
        month,
        DragTarget<String>(
          key: Key('lane-${rows[i]}'),
          onAcceptWithDetails: (d) => widget.onPin?.call(d.data, rows[i]),
          builder: (context, candidates, _) {
            final key = candidates.firstOrNull;
            if (key == null) return child;
            // Dropped here it would overlap a bar of this lane, and go
            // to the overflow rows: shown before it is let go.
            final over =
                rows[i] < lanes.lanes &&
                lanes.laneOf.containsKey(key) &&
                lanesWithPin(lanes, key, rows[i]).overflow.contains(key);
            return DecoratedBox(
              key: Key(over ? 'lane-drop-over' : 'lane-drop'),
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                color: over
                    ? red.withValues(alpha: 0.18)
                    : c.selected.withValues(alpha: 0.5),
              ),
              child: child,
            );
          },
        ),
      ),
    );
  }

  /// Lane [r] has work in [w].
  static bool _laneIn(LaneLayout lanes, int r, ChartWindow w) =>
      lanes.spans.any(
        (s) =>
            lanes.laneOf[s.key] == r &&
            w.indexOf(s.end) >= 0 &&
            w.indexOf(s.start) < w.days,
      );

  /// The month view runs to the last work's month (at least two on).
  DateTime _lastMonth(LaneLayout lanes) {
    var last = DateTime(widget.now.year, widget.now.month + 2);
    for (final s in lanes.spans) {
      final d = s.end.toLocal();
      if (d.isAfter(last)) last = DateTime(d.year, d.month);
    }
    return last;
  }

  /// The opened work's head (its list line, a tap closes) and details.
  Widget _openPanel(BuildContext context, PartGroup g) {
    final w = widget.wiring!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PartLine(
          group: g,
          now: widget.now,
          dayStartMinutes: 0,
          expanded: true,
          selected: false,
          signals: w.signals[g.key],
          onDue: w.onDue == null ? null : (d) => w.onDue!(g, d),
          onTap: _close,
        ),
        Flexible(
          child: SingleChildScrollView(child: w.details(g, client: true)),
        ),
      ],
    );
  }

  /// The board, with the opened work's panel beside it (landscape) or
  /// under it (portrait), so the chart stays in view.
  Widget _withSide(BuildContext context, Widget board) {
    final g = _openGroup;
    if (g == null || widget.wiring == null) {
      return board;
    }
    // A tap on the board off every bar (bars take their own taps first:
    // the deepest tap wins) closes the details.
    board = GestureDetector(
      key: const Key('work-blank'),
      behavior: HitTestBehavior.opaque,
      onTap: _close,
      child: board,
    );
    final c = AppColors.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final beside = box.maxWidth > box.maxHeight;
        final panel = DecoratedBox(
          key: const Key('work-open-panel'),
          decoration: BoxDecoration(
            color: c.panel,
            border: beside
                ? Border(left: BorderSide(color: c.line))
                : Border(top: BorderSide(color: c.line)),
          ),
          child: _openPanel(context, g),
        );
        return beside
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: board),
                  SizedBox(
                    width: (box.maxWidth * 0.42).clamp(280.0, 420.0),
                    child: panel,
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: board),
                  SizedBox(height: box.maxHeight * 0.5, child: panel),
                ],
              );
      },
    );
  }

  /// 「라인」 over the lane labels, with + to add one.
  ToolbarBasis get _basis => ToolbarBasis(Icons.person_outline, S.myPlan.t);

  /// The chart's tools: a new lane, the lanes' auto placing (while some
  /// are pinned), today and the zoom (not in the month view), the month
  /// view and the ruler's rows.
  List<Widget> _tools(LaneLayout? lanes, {required bool band}) => [
    if (widget.onDropCard != null)
      // The tray's button first, with its word (the user could not find
      // it as a bare icon, 2026-11-29); filled while the tray is open.
      ToolbarButton(
        key: const Key('tray-toggle'),
        label: S.cardTray.t,
        icon: Icons.inventory_2_outlined,
        showLabel: true,
        selected: _tray,
        onTap: () => setState(() => _tray = !_tray),
      ),
    ...?widget.toolbar,
    if (widget.onAddLane case final add?)
      ToolbarButton(
        key: const Key('lane-add'),
        label: S.addLane.t,
        icon: Icons.add,
        selected: false,
        onTap: add,
      ),
    if (lanes != null && lanes.pinned.isNotEmpty)
      ToolbarButton(
        key: const Key('lanes-auto'),
        label: S.autoPlace.t,
        icon: Icons.auto_fix_high,
        selected: false,
        onTap: widget.onClearPins,
      ),
    if (!band) ...[
      const TodayButton(),
      ValueListenableBuilder<int>(
        valueListenable: _window.shown,
        builder: (context, shown, _) => ZoomDrag(days: shown),
      ),
    ],
    const ChartPeriodPicker(),
    const RulerRowsButton(tab: RulerTab.work),
  ];

  String _laneName(int r) =>
      widget.laneNames.elementAtOrNull(r) ?? S.laneN.f({'n': r + 1});

  Widget _laneLabel(BuildContext context, LaneLayout lanes, int r) {
    final over = r >= lanes.lanes;
    final red = Theme.of(context).colorScheme.error;
    final label = Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(left: 10, right: 4),
        child: FitText(
          over ? S.overflow.t : _laneName(r),
          tooltip: false,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: over ? red : null,
          ),
        ),
      ),
    );
    final edit = widget.onEditLane;
    if (over || edit == null) return label;
    // A tap opens the lane's edit window (유저 2026-11-30: nothing
    // waits behind a long press where a tap does nothing).
    return InkWell(
      key: Key('lane-label-$r'),
      onTap: () => _editLane(context, r, lanes.lanes, edit),
      child: label,
    );
  }

  Future<void> _editLane(
    BuildContext context,
    int r,
    int count,
    void Function(int lane, {String? name, bool remove}) edit,
  ) async {
    final name = TextEditingController(
      text: widget.laneNames.elementAtOrNull(r) ?? '',
    );
    final answer = await showInstantDialog<({String? name, bool remove})>(
      context: context,
      builder: (context) => AlertDialog(
        title: DialogTitle(Icons.view_stream_outlined, S.laneN.f({'n': r + 1})),
        content: TextField(
          key: const Key('lane-name'),
          controller: name,
          autofocus: true,
          decoration: InputDecoration(
            labelText: S.name.t,
            hintText: S.laneN.f({'n': r + 1}),
          ),
          onSubmitted: (v) =>
              Navigator.of(context).pop((name: v, remove: false)),
        ),
        actions: [
          TextButton.icon(
            key: const Key('lane-delete'),
            onPressed: count <= 1
                ? null
                : () => Navigator.of(context).pop((name: null, remove: true)),
            icon: const Icon(Icons.delete_outline, size: 18),
            label: Text(S.deleteLane.t),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(S.cancel.t),
          ),
          FilledButton(
            key: const Key('lane-ok'),
            onPressed: () =>
                Navigator.of(context).pop((name: name.text, remove: false)),
            child: Text(S.ok.t),
          ),
        ],
      ),
    );
    name.dispose();
    if (answer == null) return;
    edit(r, name: answer.name, remove: answer.remove);
  }

  Widget _bar(
    Span s,
    ValueListenable<ChartWindow> window,
    LaneLayout lanes,
    Color red,
  ) {
    // A plan span's bar names its card in [Span.group].
    final g = widget.parts[s.group];
    final span = s.key.startsWith('span:')
        ? int.tryParse(s.key.substring(5))
        : null;
    final label = g == null ? s.key : workBarLabel(g);
    // The stage's colour; work past the lanes is ringed red.
    final color = g == null ? stageTones.first : stageColor(g.stageName);
    // Past the lanes: ringed red.
    final over = lanes.overflow.contains(s.key);
    // Done, handed off or put away work only shows where there is room:
    // it keeps no lane, so it is not dragged between them.
    final trailing = lanes.trailing.contains(s.key);
    return ChartBar(
      key: Key('work-bar-${s.key}'),
      window: window,
      start: s.start,
      end: s.end,
      color: color,
      textColor: barInk,
      outline: over ? red : null,
      faded: g?.faded ?? false,
      stage: g == null ? null : stageText(g.stageName),
      hint: g == null ? null : barHint(g, s.start, s.end),
      label: label,
      onDates: g == null
          ? null
          : span != null
          ? (widget.onSpan == null
                ? null
                : (a, b) => widget.onSpan!(span, a, b))
          : (widget.onPlan == null ? null : (a, b) => widget.onPlan!(g, a, b)),
      wrapBody: (face) {
        final open = _open == s.group;
        final ring = open
            ? DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  border: Border.all(color: barInk, width: 2),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: face,
              )
            : face;
        if (trailing) return ring;
        final body = LongPressDraggable<String>(
          data: s.key,
          feedback: Material(
            color: color,
            borderRadius: BorderRadius.circular(5),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Text(
                g == null ? label : '${stageText(g.stageName)}  $label',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: barInk,
                ),
              ),
            ),
          ),
          childWhenDragging: Opacity(opacity: 0.4, child: face),
          child: ring,
        );
        return body;
      },
      onTap: g == null || widget.wiring == null ? null : () => _show(s.group),
    );
  }
}

/// Where [key]'s bar is held in [l]: its lane, or the overflow rows.
int _heldLane(LaneLayout l, String key) {
  final lane = l.laneOf[key]!;
  return lane < l.lanes ? lane : overflowPin;
}

/// The layout the document will answer with after a change, drawn
/// ahead of it: [spans] on [l]'s lanes with [pinned], the bars in
/// [moved] giving way — by [settledPins] and [layoutLanes], the
/// document's own rule (no copy of it here).
LaneLayout _settled(
  LaneLayout l,
  List<Span> spans,
  Map<String, int> pinned,
  String moved,
) => layoutLanes(
  spans,
  l.lanes,
  pinned: settledPins(
    spans,
    l.lanes,
    pinned: pinned,
    moved: {moved},
    trailing: l.trailing,
  ),
  trailing: l.trailing,
);

/// [l] once [key]'s bar runs [start]..[end]: a change of dates holds
/// every bar where it shows, and the changed one gives way.
LaneLayout lanesWithDates(
  LaneLayout l,
  String key,
  DateTime start,
  DateTime end,
) => _settled(
  l,
  [
    for (final s in l.spans)
      if (s.key == key) Span(key, start, end, group: s.group) else s,
  ],
  {for (final s in l.spans) s.key: _heldLane(l, s.key)},
  key,
);

/// [l] once [key]'s bar is dropped on [lane] (past the lanes: the
/// overflow rows).
LaneLayout lanesWithPin(LaneLayout l, String key, int lane) =>
    _settled(l, l.spans, {
      for (final k in l.pinned) k: _heldLane(l, k),
      key: lane < l.lanes ? lane : overflowPin,
    }, key);

/// 「별빛 정류장 #07 · 4 cut」, after the bar's stage name.
String workBarLabel(PartGroup g) =>
    '${g.workTitle} ${g.episodeNumber} · '
    '${g.kind == GroupKind.items ? groupCount(g) : '${g.total} cut'}';
