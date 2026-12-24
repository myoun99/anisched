// What the schedule and the work chart share around their rows: the days
// in view, the tools that move them, the banded views, the opened card.
part of 'chart.dart';

/// Where a chart draws one board: its days, and in a banded view the
/// band's own ruler and corner.
class ChartPlace {
  const ChartPlace._({
    required this.window,
    required this.ruler,
    this.slide,
    this.band,
    this.corner,
  });

  final ValueListenable<ChartWindow> window;

  /// The ruler rows this board shows.
  final ValueListenable<RulerRows>? ruler;

  /// The part of a day the running view is scrolled past its window's
  /// start; null in a band.
  final ValueListenable<double>? slide;

  /// The month or year view's span; null in the running view.
  final ChartPeriod? band;

  /// A band names its month or year in the corner, not in the ruler.
  final Widget? corner;

  bool get banded => band != null;
}

/// A chart tab: the tools in one row (its own, then the zoom —
/// not in a banded view — the span and the ruler's rows),
/// [under] it, then the chart — the running view, or a band for each
/// month or year — every board built by [board] for its [ChartPlace].
/// The scroll, the zoom and the span are shared by both charts.
class ChartFrame extends StatefulWidget {
  const ChartFrame({
    super.key,
    required this.tab,
    required this.tools,
    required this.now,
    required this.size,
    required this.labelWidth,
    required this.ends,
    required this.board,
    this.under,
    this.around,
  });

  final RulerTab tab;
  final List<Widget> tools;
  final DateTime now;
  final SizeClass size;
  final double labelWidth;

  /// The bars' ends: the banded views run to the last one's band.
  final Iterable<DateTime> Function() ends;

  /// One board; null while there is nothing to draw yet.
  final Widget Function(BuildContext context, ChartPlace place)? board;

  /// Between the tools and the chart (the card tray).
  final Widget? under;

  /// Wraps the chart (the opened card beside it).
  final Widget Function(Widget chart)? around;

  @override
  State<ChartFrame> createState() => _ChartFrameState();
}

class _ChartFrameState extends State<ChartFrame> {
  /// The running view's days; only the board's date parts follow it.
  late final _window = RunningWindow(widget.now, widget.size);

  @override
  void didUpdateWidget(ChartFrame old) {
    super.didUpdateWidget(old);
    _window.update(widget.now, widget.size);
  }

  @override
  void dispose() {
    _window.dispose();
    super.dispose();
  }

  /// The banded views run from last month (last year) to the last end's
  /// band (at least two months on).
  DateTime _first(ChartPeriod span) => span == ChartPeriod.year
      ? DateTime(widget.now.year - 1)
      : DateTime(widget.now.year, widget.now.month - 1);

  DateTime get _last {
    var last = DateTime(widget.now.year, widget.now.month + 2);
    for (final end in widget.ends()) {
      final d = end.toLocal();
      if (d.isAfter(last)) last = DateTime(d.year, d.month);
    }
    return last;
  }

  List<Widget> _tools(ChartPeriod span) => [
    ...widget.tools,
    if (span == ChartPeriod.running) ...[
      ValueListenableBuilder<int>(
        valueListenable: _window.shown,
        builder: (context, shown, _) => ZoomDrag(days: shown),
      ),
    ],
    const ChartPeriodPicker(),
    RulerRowsButton(tab: widget.tab),
  ];

  Widget _chart(BuildContext context, ChartPeriod span) {
    final board = widget.board;
    if (board == null) return const SizedBox.shrink();
    final rows = rulerRows[widget.tab]!;
    if (span != ChartPeriod.running) {
      return PeriodStack(
        labelWidth: widget.labelWidth,
        span: span,
        current: widget.now,
        first: _first(span),
        last: _last,
        band: (context, w) => board(
          context,
          ChartPlace._(
            window: FixedWindow(w),
            ruler: PeriodRuler(rows, span),
            band: span,
            corner: PeriodCorner(start: w.start, span: span, rows: rows),
          ),
        ),
      );
    }
    return ValueListenableBuilder<int>(
      valueListenable: _window.shown,
      // The viewport only needs the day count (a zoom).
      builder: (context, shown, child) => ChartViewport(
        days: shown,
        labelWidth: widget.labelWidth,
        child: child!,
      ),
      child: board(
        context,
        ChartPlace._(window: _window, ruler: rows, slide: _window.slide),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chart = ValueListenableBuilder<ChartPeriod>(
      valueListenable: chartPeriod,
      builder: (context, span, _) => _chart(context, span),
    );
    return ColoredBox(
      color: AppColors.of(context).panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The tools in one row at the right, wrapped onto a second
          // when they do not fit — in every span, on every screen
          // (유저 2026-11-29).
          ValueListenableBuilder<ChartPeriod>(
            valueListenable: chartPeriod,
            builder: (context, span, _) => ViewToolbar(children: _tools(span)),
          ),
          ?widget.under,
          Expanded(child: widget.around?.call(chart) ?? chart),
        ],
      ),
    );
  }
}

/// A chart view that opens cards: which one is open is [OpenCard]'s,
/// handed in by the shell ([given]) or, without one, the view's own.
mixin OpensCards<T extends StatefulWidget> on State<T> {
  OpenCard? get given;

  late final OpenCard opened = given ?? OpenCard();

  @override
  void initState() {
    super.initState();
    opened.addListener(_openedMoved);
  }

  void _openedMoved() => setState(() {});

  @override
  void dispose() {
    opened.removeListener(_openedMoved);
    if (given == null) opened.dispose();
    super.dispose();
  }
}

/// The month in sight on a chart, for the head: the first day shown's,
/// its year small above it. A banded view holds many: the chart's [word].
class ChartMonth extends StatefulWidget {
  const ChartMonth({
    super.key,
    required this.now,
    required this.size,
    required this.word,
  });

  final DateTime now;
  final SizeClass size;
  final String word;

  @override
  State<ChartMonth> createState() => _ChartMonthState();
}

class _ChartMonthState extends State<ChartMonth> {
  final _moves = Listenable.merge([chartView, chartPeriod]);
  late (int year, int month)? _month = _inSight();

  /// Null: a banded view.
  (int, int)? _inSight() {
    if (chartPeriod.value != ChartPeriod.running) return null;
    final d = ChartWindow.of(widget.now, widget.size, chartView.value).start;
    return (d.year, d.month);
  }

  /// Every pixel of a drag comes by here: built again only for another
  /// month.
  void _moved() {
    final m = _inSight();
    if (m != _month) setState(() => _month = m);
  }

  @override
  void initState() {
    super.initState();
    _moves.addListener(_moved);
  }

  @override
  void didUpdateWidget(ChartMonth old) {
    super.didUpdateWidget(old);
    _month = _inSight();
  }

  @override
  void dispose() {
    _moves.removeListener(_moved);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => switch (_month) {
    (final year, final month) => HeadTitle(monthName(month), over: '$year'),
    null => HeadTitle(widget.word),
  };
}
