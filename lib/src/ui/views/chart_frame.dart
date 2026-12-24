// What the schedule and the work chart share around their rows: the days
// in view, the banded views, the opened card.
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
  /// start; in a band only while a card is open over its end.
  final ValueListenable<double>? slide;

  /// The month or year view's span; null in the running view.
  final ChartPeriod? band;

  /// A band names its month or year in the corner, not in the ruler.
  final Widget? corner;

  bool get banded => band != null;
}

/// A chart tab: the running view, or a band for each month or year, every
/// board built by [board] for its [ChartPlace]. The scroll, the zoom, the
/// span and the ruler's rows are shared by both charts.
class ChartFrame extends StatefulWidget {
  const ChartFrame({
    super.key,
    required this.now,
    required this.size,
    required this.labelWidth,
    required this.ends,
    required this.board,
    required this.opened,
  });

  final DateTime now;
  final SizeClass size;
  final double labelWidth;

  /// The bars' ends: the banded views run to the last one's band.
  final Iterable<DateTime> Function() ends;

  /// One board; null while there is nothing to draw yet.
  final Widget Function(BuildContext context, ChartPlace place)? board;

  /// The open card: a tap off every bar closes it.
  final OpenCard opened;

  @override
  State<ChartFrame> createState() => _ChartFrameState();
}

class _ChartFrameState extends State<ChartFrame> {
  /// The running view's days; only the board's date parts follow it.
  late final _window = RunningWindow(widget.now, widget.size);

  /// The room a card beside the chart takes, or would ([CardSide]).
  CardSide? _side;

  /// How much of the days is in sight.
  double _share = 1;

  /// A band's days scrolled past its start while a card is open over its
  /// end.
  final _bandSlide = ValueNotifier<double>(0);

  /// Where a press is, while it is told to what is under it.
  double? _press;

  void _measure() {
    final was = _share;
    _share = switch (_side) {
      final s? when s.open => s.leaves(widget.labelWidth),
      _ => 1,
    };
    if (_share == 1 && was != 1) _bandSlide.value = 0;
    _window.update(widget.now, widget.size, share: _share);
  }

  @override
  void initState() {
    super.initState();
    widget.opened.addListener(_cardOpens);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _side = CardSide.maybeOf(context);
    _measure();
  }

  @override
  void didUpdateWidget(ChartFrame old) {
    super.didUpdateWidget(old);
    if (old.opened != widget.opened) {
      old.opened.removeListener(_cardOpens);
      widget.opened.addListener(_cardOpens);
    }
    _measure();
  }

  @override
  void dispose() {
    widget.opened.removeListener(_cardOpens);
    _window.dispose();
    _bandSlide.dispose();
    super.dispose();
  }

  /// What stays in sight right of a bar pressed under the card's place.
  static const _clear = 56.0;

  /// The bar pressed opened its card. Its day stays under the finger,
  /// unless the card would lie over it: then the days move only so far
  /// that it does not.
  void _cardOpens() {
    final (press, side) = (_press, _side);
    if (press == null || side == null || widget.opened.value == null) return;
    final over = press - (side.full - side.side - _clear);
    if (over <= 0) return;
    final days = side.full - widget.labelWidth;
    if (chartPeriod.value == ChartPeriod.running) {
      chartView.value = chartView.value.scrolled(
        over * _window.shown.value / days,
      );
    } else {
      _slideBand(over / days, side.leaves(widget.labelWidth));
    }
  }

  /// Slides the bands by [by] of their width, [share] of it in sight.
  void _slideBand(double by, double share) {
    final n = chartPeriod.value == ChartPeriod.year ? 365 : 31;
    _bandSlide.value = (_bandSlide.value + by * n).clamp(0, n * (1 - share));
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

  Widget _chart(BuildContext context, ChartPeriod span) {
    final board = widget.board;
    if (board == null) return const SizedBox.shrink();
    final rows = rulerRows;
    if (span != ChartPeriod.running) {
      final slide = _share == 1 ? null : _bandSlide;
      final stack = PeriodStack(
        labelWidth: widget.labelWidth,
        span: span,
        current: widget.now,
        first: _first(span),
        last: _last,
        band: (context, w) => board(
          context,
          ChartPlace._(
            window: FixedWindow(w.seen(_share), slide: slide),
            slide: slide,
            ruler: PeriodRuler(rows, span),
            band: span,
            corner: PeriodCorner(start: w.start, span: span, rows: rows),
          ),
        ),
      );
      if (slide == null) return stack;
      // The rest of the band is a sideways drag away.
      return quickHorizontalDrag(
        behavior: HitTestBehavior.translucent,
        calmBefore: widget.labelWidth,
        onUpdate: (d) =>
            _slideBand(-d.delta.dx / (_side!.full - widget.labelWidth), _share),
        child: stack,
      );
    }
    return ValueListenableBuilder<int>(
      valueListenable: _window.shown,
      // The viewport only needs the day count (a zoom).
      builder: (context, shown, child) => ChartViewport(
        days: shown,
        labelWidth: widget.labelWidth,
        share: _share,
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
      child: ValueListenableBuilder<String?>(
        valueListenable: widget.opened,
        builder: (context, key, child) => GestureDetector(
          key: const Key('chart-blank'),
          behavior: HitTestBehavior.opaque,
          onTap: key == null ? null : widget.opened.close,
          child: child,
        ),
        // The tap is told right after the finger is up: the press is known
        // for that long, and no longer.
        child: Listener(
          onPointerUp: (e) {
            _press = e.localPosition.dx;
            scheduleMicrotask(() => _press = null);
          },
          child: chart,
        ),
      ),
    );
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
