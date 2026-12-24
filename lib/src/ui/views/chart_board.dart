// The board: header, background, rows of bars and the drag preview, each its
// own layer.
part of 'chart.dart';

/// The bar being dragged: where it would land, painted on its own layer.
class ChartDrag {
  const ChartDrag(this.rect, this.color);

  /// In global coordinates.
  final Rect rect;
  final Color color;
}

/// Hands the board's drag-preview notifier to its bars.
class _DragScope extends InheritedWidget {
  const _DragScope({required this.drag, required super.child});

  final ValueNotifier<ChartDrag?> drag;

  @override
  bool updateShouldNotify(_DragScope old) => old.drag != drag;
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(this.drag, this.box, this.ink) : super(repaint: drag);

  final ValueNotifier<ChartDrag?> drag;
  final RenderBox? Function() box;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    ChartPaints.preview++;
    final d = drag.value;
    final b = box();
    if (d == null || b == null || !b.attached) return;
    final r = d.rect.shift(-b.localToGlobal(Offset.zero));
    final rr = RRect.fromRectAndRadius(r, const Radius.circular(4));
    canvas.drawRRect(rr, Paint()..color = d.color.withValues(alpha: 0.55));
    canvas.drawRRect(
      rr,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_PreviewPainter old) => old.ink != ink;
}

/// The drag-preview layer over [child] (rows of bars, their label column
/// [labelWidth] wide): its bars publish where they would land
/// ([_DragScope]) and only this layer redraws.
class _DragLayer extends StatefulWidget {
  const _DragLayer({required this.labelWidth, required this.child});

  final double labelWidth;
  final Widget child;

  @override
  State<_DragLayer> createState() => _DragLayerState();
}

class _DragLayerState extends State<_DragLayer> {
  final _drag = ValueNotifier<ChartDrag?>(null);
  final _previewKey = GlobalKey();

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _DragScope(
    drag: _drag,
    child: Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        Padding(
          padding: EdgeInsets.only(left: widget.labelWidth),
          child: IgnorePointer(
            child: ClipRect(
              child: RepaintBoundary(
                child: CustomPaint(
                  key: _previewKey,
                  painter: _PreviewPainter(
                    _drag,
                    () =>
                        _previewKey.currentContext?.findRenderObject()
                            as RenderBox?,
                    Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

/// The chart both date tabs use: a header, then rows of a label column
/// and a date area, in layers — background (rest days, day lines), today's
/// column, the rows with their bars, and the drag preview — each behind
/// its own repaint boundary, so dragging redraws the preview only and
/// scrolling the dates leaves the bars' data alone.
class ChartBoard extends StatefulWidget {
  const ChartBoard({
    super.key,
    required this.window,
    required this.today,
    this.days = const ChartDays(),
    required this.labelWidth,
    required this.rowCount,
    required this.label,
    required this.bars,
    this.rowKey,
    this.rowMadeOf,
    this.rowWrap,
    this.rowTint,
    this.onReorder,
    this.corner,
    this.below,
    this.shrinkWrap = false,
    this.onDayTap,
    this.onDayEvent,
    this.ruler,
    this.foot,
  });

  /// Under the last row, a row high (the work chart's 「＋ 라인」); not with
  /// [onReorder].
  final Widget? foot;

  /// Which ruler rows show (the charts' [rulerRows]); null: the
  /// defaults.
  final ValueListenable<RulerRows>? ruler;

  /// What opens under a row, the full width of the board (label column
  /// and dates); null when the row is closed.
  final Widget? Function(BuildContext context, int row)? below;

  /// The days shown: a running window that scrolls and zooms
  /// ([RunningWindow]), or a month's ([FixedWindow]). Only the parts that
  /// depend on it listen — the header, the background and each row's bar
  /// area — so moving the days leaves the row labels alone.
  final ValueListenable<ChartWindow> window;
  final DateTime today;

  /// Rest weekdays, days off and holidays, marked on the background.
  final ChartDays days;

  /// The ruler's tap (a new event of no episode) and its events'
  /// taps; see [ChartHeader].
  final ValueChanged<DateTime>? onDayTap;
  final ValueChanged<EventRow>? onDayEvent;

  /// A band of an outer scroll ([PeriodStack]): the board is a sliver —
  /// its header, then only its rows in sight — and its bars preview on
  /// the stack's drag layer.
  final bool shrinkWrap;
  final double labelWidth;
  final int rowCount;

  /// The board's drag-preview layer, for a drop target among its rows
  /// (a tray card over a lane): set it to show where a bar would land.
  static ValueNotifier<ChartDrag?>? previewOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_DragScope>()?.drag;

  /// The header's left cell, over the row labels, as tall as the ruler:
  /// a month band's name; empty in the running view.
  final Widget? corner;

  /// The row's label column.
  final Widget Function(BuildContext context, int row) label;

  /// The row's bars ([ChartBar]s) over the date area.
  final List<Widget> Function(
    BuildContext context,
    int row,
    ValueListenable<ChartWindow> window,
  )
  bars;

  /// Everything a row shows, for [Kept]: the row is built again only
  /// when one of these is not what it was. Null: built every time.
  final List<Object?> Function(int row)? rowMadeOf;

  /// Keeps a row's identity (needed with [onReorder]).
  final Key Function(int row)? rowKey;

  /// Wraps a whole row, e.g. as a drop target.
  final Widget Function(int row, Widget child)? rowWrap;

  /// A wash over a row's date area (e.g. overflow lanes).
  final Color? Function(int row)? rowTint;

  /// Rows can be reordered by their [ReorderableDragStartListener]s.
  final void Function(int from, int to)? onReorder;

  static const rowExtent = 46.0;
  // A bar fills its row but for a hair above and below, where the row's
  // background (stripes, days off) just shows.
  static const barTop = 2.0;
  static const barHeight = 42.0;

  @override
  State<ChartBoard> createState() => _ChartBoardState();
}

final _defaultRows = ValueNotifier<RulerRows>(defaultRulerRows);

class _ChartBoardState extends State<ChartBoard> {
  /// A running window's part day ([RunningWindow.slide]): the date areas
  /// slide by it, painted only. None for a month's fixed window.
  ValueListenable<double>? get _slide => switch (widget.window) {
    final RunningWindow w => w.slide,
    _ => null,
  };

  /// Row [i], kept while what it is made of stays the same.
  Widget _row(BuildContext context, int i) {
    final madeOf = widget.rowMadeOf;
    if (madeOf == null) return _build(context, i);
    return Kept(
      key: widget.rowKey?.call(i),
      of: [
        ...madeOf(i),
        widget.window,
        widget.labelWidth,
        widget.shrinkWrap,
        chartDay(widget.today),
        // Only a band's rows paint the ground themselves.
        if (widget.shrinkWrap) widget.days,
      ],
      builder: (context) => _build(context, i),
    );
  }

  Widget _build(BuildContext context, int i) {
    final c = AppColors.of(context);
    final tint = widget.rowTint?.call(i);
    // The grid's row line, as the columns' (a sheet's grid).
    Widget row = DecoratedBox(
      key: widget.rowKey?.call(i),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: chartGrid(context))),
      ),
      child: Row(
        children: [
          SizedBox(
            width: widget.labelWidth,
            child: ColoredBox(color: c.panel, child: widget.label(context, i)),
          ),
          // The bars follow the window by layout: a scroll of the dates
          // rebuilds no row.
          Expanded(
            child: DaySlide(
              window: widget.window,
              slide: _slide,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // A band's rows come and go as it scrolls: each paints
                  // its own stretch of the ground.
                  if (widget.shrinkWrap) _ground(),
                  if (tint != null) ColoredBox(color: tint),
                  // The row's line over its own ground (the running
                  // view's ground lies under the whole rows).
                  if (widget.shrinkWrap)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: SizedBox(
                        height: 1,
                        width: double.infinity,
                        child: ColoredBox(color: chartGrid(context)),
                      ),
                    ),
                  ...widget.bars(context, i, widget.window),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    if (widget.below != null || widget.shrinkWrap) {
      // No fixed extent then: each row keeps its own height.
      row = SizedBox(height: ChartBoard.rowExtent, child: row);
    }
    if (widget.below != null) {
      if (widget.below!(context, i) case final open?) {
        row = Column(
          key: widget.rowKey?.call(i),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [row, open],
        );
      } else if (widget.rowKey != null) {
        row = KeyedSubtree(key: widget.rowKey!(i), child: row);
      }
    }
    if (widget.rowWrap case final wrap?) row = wrap(i, row);
    return row;
  }

  /// The days' ground under the rows, its stripes on the ruler's rung
  /// (which hangs on whether the ruler shows weekdays).
  Widget _ground() => ValueListenableBuilder<RulerRows>(
    valueListenable: widget.ruler ?? _defaultRows,
    builder: (context, rows, _) => _DayLayers(
      window: widget.window,
      today: widget.today,
      days: widget.days,
      weekdays: rows.weekday,
      columns: true,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final reorder = widget.onReorder;
    // The ground follows the window by paint alone.
    final layers = Padding(
      padding: EdgeInsets.only(left: widget.labelWidth),
      child: DaySlide(window: widget.window, slide: _slide, child: _ground()),
    );
    final rows = RepaintBoundary(
      child: OwnScroll(
        builder: (controller) => Scrollbar(
          controller: controller,
          child: reorder == null
              ? ListView.builder(
                  controller: controller,
                  padding: EdgeInsets.only(bottom: PillArea.room(context)),
                  itemCount: widget.rowCount + (widget.foot == null ? 0 : 1),
                  // Rows can open (below): heights vary then.
                  itemExtent: widget.below == null
                      ? ChartBoard.rowExtent
                      : null,
                  itemBuilder: (context, i) =>
                      i < widget.rowCount ? _row(context, i) : widget.foot!,
                )
              : ReorderableListView.builder(
                  scrollController: controller,
                  padding: EdgeInsets.only(bottom: PillArea.room(context)),
                  buildDefaultDragHandles: false,
                  itemCount: widget.rowCount,
                  itemExtent: widget.below == null
                      ? ChartBoard.rowExtent
                      : null,
                  onReorderItem: reorder,
                  itemBuilder: _row,
                ),
        ),
      ),
    );
    final header = DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: widget.labelWidth,
            child: ValueListenableBuilder<RulerRows>(
              valueListenable: widget.ruler ?? _defaultRows,
              builder: (context, rows, _) => SizedBox(
                height: ChartHeader.layout(rows).height,
                child: widget.corner,
              ),
            ),
          ),
          Expanded(
            child: ValueListenableBuilder<ChartWindow>(
              valueListenable: widget.window,
              builder: (context, window, _) => DaySlide(
                window: widget.window,
                slide: _slide,
                child: ValueListenableBuilder<RulerRows>(
                  valueListenable: widget.ruler ?? _defaultRows,
                  builder: (context, rows, _) => ChartHeader(
                    window: window,
                    today: widget.today,
                    days: widget.days,
                    rows: rows,
                    onDayTap: widget.onDayTap,
                    onEvent: widget.onDayEvent,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    if (widget.shrinkWrap) {
      // A band in an outer scroll: its header, then only the rows in
      // sight (a sliver), under the stack's own drag layer.
      return _SlideScope(
        slide: _slide,
        child: SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(child: header),
            SliverList.builder(itemCount: widget.rowCount, itemBuilder: _row),
          ],
        ),
      );
    }
    return _SlideScope(
      slide: _slide,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(
            child: _DragLayer(
              labelWidth: widget.labelWidth,
              child: Stack(fit: StackFit.expand, children: [layers, rows]),
            ),
          ),
        ],
      ),
    );
  }
}
