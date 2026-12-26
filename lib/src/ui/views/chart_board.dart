// The board: header, background, rows of bars and the drag preview, each its
// own layer.
part of 'chart.dart';

/// The bar being dragged: where it would land, painted on its own layer.
class ChartDrag {
  const ChartDrag(this.rect, this.color, {this.text, this.clash = false});

  /// In global coordinates.
  final Rect rect;
  final Color color;

  /// The days it would take ([chartDaysText]), over it.
  final String? text;

  /// It could not lie there: ringed red.
  final bool clash;
}

/// Days [a] to [b] of a chart in words: 「12/3(목) ~ 12/5(토) · 3일」.
String chartDaysText(DateTime a, DateTime b) => [
  daysText(startOfDay(a), startOfDay(b)),
  ?chartLengthText(a, b),
].join(' · ');

/// The length of the dates [a] to [b], in words; null for one day.
String? chartLengthText(DateTime a, DateTime b) =>
    spanLengthText(startOfDay(a), startOfDay(b));

/// A day marked down the whole chart — a dashed line at its end, under
/// the bars, its [text] on the ruler (the open card's deadline). [day] is
/// a date.
typedef ChartMark = ({DateTime day, String text});

/// Where what is dragged over a chart would land. It shows only as long
/// as its owner, the bar or row it is dragged from or over, is on the
/// screen: one taken away in the middle of its drag (scrolled off, or
/// moved by another device's save) is never told the end of it, and what
/// it showed would stay (유저 2026-12-25).
class DragPreview extends ChangeNotifier
    implements ValueListenable<ChartDrag?> {
  ChartDrag? _shown;
  BuildContext? _owner;
  bool _watching = false;
  bool _disposed = false;

  @override
  ChartDrag? get value => _shown;

  void show(BuildContext owner, ChartDrag drag) {
    _owner = owner;
    _shown = drag;
    notifyListeners();
    _watch();
  }

  void clear() {
    if (_shown == null) return;
    _owner = null;
    _shown = null;
    notifyListeners();
  }

  /// Widgets only go in a frame: after each one, whether the owner has.
  void _watch() {
    if (_watching) return;
    _watching = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _watching = false;
      if (_disposed || _shown == null) return;
      if (_owner!.mounted) {
        _watch();
      } else {
        clear();
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Hands the board's drag preview to its bars.
class _DragScope extends InheritedWidget {
  const _DragScope({required this.drag, required super.child});

  final DragPreview drag;

  static DragPreview? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_DragScope>()?.drag;

  @override
  bool updateShouldNotify(_DragScope old) => old.drag != drag;
}

class _PreviewPainter extends CustomPainter {
  _PreviewPainter(
    this.drag,
    this.box, {
    required this.ink,
    required this.ground,
    required this.red,
    required this.style,
  }) : super(repaint: drag);

  final DragPreview drag;
  final RenderBox? Function() box;
  final Color ink;
  final Color ground;
  final Color red;
  final TextStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    ChartPaints.preview++;
    final d = drag.value;
    final b = box();
    if (d == null || b == null || !b.attached) return;
    final r = d.rect.shift(-b.localToGlobal(Offset.zero));
    final rr = RRect.fromRectAndRadius(r, const Radius.circular(7));
    canvas.drawRRect(rr, Paint()..color = d.color.withValues(alpha: 0.55));
    canvas.drawRRect(
      rr,
      Paint()
        ..color = d.clash ? red : ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = d.clash ? 2.5 : 1.5,
    );
    if (d.text case final words?) _words(canvas, size, r, words);
  }

  /// The words on a dark tag over the bar — clear of the finger — or
  /// under it at the chart's top; always whole on the chart.
  void _words(Canvas canvas, Size size, Rect bar, String words) {
    final t = TextPainter(
      text: TextSpan(
        text: words,
        style: style.copyWith(
          fontSize: 12.5,
          color: ground,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final (w, h) = (t.width + 16, t.height + 8);
    final room = size.width - w - 4;
    final x = (bar.center.dx - w / 2).clamp(4.0, room < 4 ? 4.0 : room);
    final y = bar.top - h - 6 < 0 ? bar.bottom + 6 : bar.top - h - 6;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h),
        const Radius.circular(7),
      ),
      Paint()..color = ink,
    );
    t
      ..paint(canvas, Offset(x + 8, y + 4))
      ..dispose();
  }

  @override
  bool shouldRepaint(_PreviewPainter old) =>
      old.ink != ink || old.ground != ground || old.style != style;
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
  final _drag = DragPreview();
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
                    ink: Theme.of(context).colorScheme.onSurface,
                    ground: Theme.of(context).colorScheme.surface,
                    red: Theme.of(context).colorScheme.error,
                    style: DefaultTextStyle.of(context).style,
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
/// and a date area, in layers from the bottom up — the ground (rest days,
/// day lines, the deadline's mark), the rows with their bars, today's
/// column over them, and the drag preview — each behind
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
    this.shrinkWrap = false,
    this.onDayTap,
    this.onDayEvent,
    this.ruler,
    this.foot,
    this.mark,
    this.rowTag,
    this.onEmpty,
    this.emptyRange = false,
    this.sightRow,
    this.rowExtent = ChartBoard.planned,
  });

  /// A row's height: [planned] or [plain].
  final double rowExtent;

  /// The open card's row: brought into sight when it opens, and kept
  /// there when the card takes room from the chart. Not in a band.
  final int? sightRow;

  /// The open card's deadline; null: none open.
  final ChartMark? mark;

  /// What a row is to the one who draws it (a lane), told back by [rowAt];
  /// null: its index.
  final int Function(int row)? rowTag;

  /// Empty days of a row held and dragged ([rowTag], first and last day);
  /// one day, the last under the finger, unless [emptyRange].
  final void Function(int row, DateTime from, DateTime to)? onEmpty;
  final bool emptyRange;

  /// The row of any chart at [global], as its [rowTag], and where it is.
  static ({int row, Rect rect})? rowAt(BuildContext context, Offset global) {
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hit, global, View.of(context).viewId);
    for (final e in hit.path) {
      if (e.target case final RenderMetaData m) {
        if (m.metaData case _RowTag(:final row)) {
          return (row: row, rect: m.localToGlobal(Offset.zero) & m.size);
        }
      }
    }
    return null;
  }

  /// Under the last row, a row high (the work chart's 「＋ 라인」); not with
  /// [onReorder].
  final Widget? foot;

  /// Which ruler rows show (the charts' [rulerRows]); null: the
  /// defaults.
  final ValueListenable<RulerRows>? ruler;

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
  static DragPreview? previewOf(BuildContext context) => _DragScope.of(context);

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

  /// Rows can be reordered by their [HoldDragRow]s.
  final void Function(int from, int to)? onReorder;

  // Bars all but fill their rows (유저 2026-12-26: the ground showed over
  // and under them): a sliver of it is left on each side.
  static const barTop = 1.5;
  static const barHeight = 39.0;

  /// A row of bars alone: the bar, the slivers and the row's line.
  static const plain = barTop + barHeight + barTop + 1;

  /// One with room for the plan's line under the bar ([ChartPlanLine]).
  static const planned = plain + ChartPlanLine.height;

  @override
  State<ChartBoard> createState() => _ChartBoardState();
}

final _defaultRows = ValueNotifier<RulerRows>(defaultRulerRows);

class _ChartBoardState extends State<ChartBoard> {
  /// A running window's part day ([RunningWindow.slide]): the date areas
  /// slide by it, painted only. None for a month all in sight.
  ValueListenable<double>? get _slide => switch (widget.window) {
    final RunningWindow w => w.slide,
    final FixedWindow w => w.slide,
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
        if (widget.shrinkWrap) ...[widget.days, widget.mark],
      ],
      builder: (context) => _build(context, i),
    );
  }

  Widget _build(BuildContext context, int i) {
    final c = AppColors.of(context);
    final tint = widget.rowTint?.call(i);
    // The grid's row line, as the columns' (a sheet's grid).
    Widget row = DecoratedBox(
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
                  if (widget.onEmpty case final done?)
                    _EmptyDays(
                      window: widget.window,
                      range: widget.emptyRange,
                      onDone: (a, b) => done(widget.rowTag?.call(i) ?? i, a, b),
                    ),
                  ...widget.bars(context, i, widget.window),
                  if (widget.shrinkWrap) _today(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    // In a band's sliver no extent is given: each row keeps its own.
    if (widget.shrinkWrap) {
      row = SizedBox(height: widget.rowExtent, child: row);
    }
    row = MetaData(
      key: widget.rowKey?.call(i),
      metaData: _RowTag(widget.rowTag?.call(i) ?? i),
      child: row,
    );
    return widget.rowWrap?.call(i, row) ?? row;
  }

  /// Today's column, the layer over the bars.
  Widget _today() => _TodayLayer(
    key: const Key('chart-today-layer'),
    window: widget.window,
    today: widget.today,
  );

  /// The days' ground under the rows, its stripes on the ruler's rung
  /// (which hangs on whether the ruler shows weekdays).
  Widget _ground() => ValueListenableBuilder<RulerRows>(
    valueListenable: widget.ruler ?? _defaultRows,
    builder: (context, rows, _) => Stack(
      fit: StackFit.expand,
      children: [
        _DayLayers(
          window: widget.window,
          days: widget.days,
          weekdays: rows.weekday,
          columns: true,
        ),
        if (widget.mark case final m?)
          IgnorePointer(
            child: CustomPaint(
              key: const Key('chart-mark'),
              painter: _MarkPainter(
                widget.window,
                m.day,
                Theme.of(context).colorScheme.error,
              ),
            ),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final reorder = widget.onReorder;
    // The ground and today follow the window by paint alone.
    Widget layer(Widget child) => Padding(
      padding: EdgeInsets.only(left: widget.labelWidth),
      child: DaySlide(window: widget.window, slide: _slide, child: child),
    );
    final rows = RepaintBoundary(
      child: OwnScroll(
        builder: (controller) => RowInSight(
          top: switch (widget.sightRow) {
            final r? => r * widget.rowExtent,
            null => null,
          },
          extent: widget.rowExtent,
          controller: controller,
          under: PillArea.room(context),
          child: Scrollbar(
            controller: controller,
            child: reorder == null
                ? ListView.builder(
                    controller: controller,
                    padding: EdgeInsets.only(bottom: PillArea.room(context)),
                    itemCount: widget.rowCount + (widget.foot == null ? 0 : 1),
                    itemExtent: widget.rowExtent,
                    itemBuilder: (context, i) =>
                        i < widget.rowCount ? _row(context, i) : widget.foot!,
                  )
                : ReorderableListView.builder(
                    scrollController: controller,
                    padding: EdgeInsets.only(bottom: PillArea.room(context)),
                    buildDefaultDragHandles: false,
                    itemCount: widget.rowCount,
                    itemExtent: widget.rowExtent,
                    onReorderItem: reorder,
                    itemBuilder: _row,
                  ),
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
                    mark: widget.mark,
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
              child: Stack(
                fit: StackFit.expand,
                children: [
                  layer(_ground()),
                  rows,
                  IgnorePointer(child: layer(_today())),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RowTag {
  const _RowTag(this.row);

  final int row;
}

/// The empty days of a row: held and dragged, the days it goes over show
/// on the preview layer, and are told when let go. A mouse holds too —
/// its plain drag here scrolls the days.
class _EmptyDays extends StatefulWidget {
  const _EmptyDays({
    required this.window,
    required this.range,
    required this.onDone,
  });

  final ValueListenable<ChartWindow> window;
  final bool range;
  final void Function(DateTime from, DateTime to) onDone;

  @override
  State<_EmptyDays> createState() => _EmptyDaysState();
}

class _EmptyDaysState extends State<_EmptyDays> {
  int _from = 0;
  int _to = 0;

  RenderBox get _box => context.findRenderObject()! as RenderBox;

  (int, int) get _days => !widget.range
      ? (_to, _to)
      : (_from < _to ? _from : _to, _from < _to ? _to : _from);

  void _show(Offset at, {bool first = false}) {
    final w = widget.window.value;
    final dw = _box.size.width / w.days;
    _to = (_box.globalToLocal(at).dx / dw).floor().clamp(0, w.days - 1);
    if (first) _from = _to;
    final (a, b) = _days;
    _DragScope.of(context)?.show(
      context,
      ChartDrag(
        _box.localToGlobal(Offset(a * dw, ChartBoard.barTop)) &
            Size((b - a + 1) * dw, ChartBoard.barHeight),
        AppColors.of(context).selected,
        text: chartDaysText(w.dayAt(a), w.dayAt(b)),
      ),
    );
  }

  void _clear() => _DragScope.of(context)?.clear();

  @override
  Widget build(BuildContext context) => HoldDragArea(
    key: const Key('empty-days'),
    behavior: HitTestBehavior.opaque,
    mouseAtOnce: false,
    onStart: (at) => _show(at, first: true),
    onMove: _show,
    onCancel: _clear,
    onDrop: () {
      _clear();
      final (a, b) = _days;
      final w = widget.window.value;
      widget.onDone(w.dayAt(a), w.dayAt(b));
    },
    child: null,
  );
}

/// [ChartMark]'s line, dashed, at the end of [day].
class _MarkPainter extends CustomPainter {
  _MarkPainter(this.window, this.day, this.color) : super(repaint: window);

  final ValueListenable<ChartWindow> window;
  final DateTime day;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = window.value;
    final x = (w.indexOf(day) + 1) * size.width / w.days - 1;
    if (x < 0 || x > size.width) return;
    final line = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (var y = 0.0; y < size.height; y += 9) {
      canvas.drawLine(Offset(x, y), Offset(x, y + 5), line);
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.window != window || old.day != day || old.color != color;
}
