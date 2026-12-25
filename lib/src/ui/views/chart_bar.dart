// A bar: its face, its ends' circles, cut ends; things placed on a row's
// days.
part of 'chart.dart';

/// Which end of a bar a drag moves.
enum BarEdge {
  start,
  end,

  /// Both ends together: the bar moves, its length kept.
  whole,
}

/// The circle on a bar's end, half out of it: dragged — at once, any
/// pointer — it moves that end. Only a picked bar has them, or one a
/// mouse rests on, so a swipe over the chart never catches one.
class BarEnd extends StatelessWidget {
  const BarEnd({super.key});

  static const size = 16.0;

  /// How far past the bar's end the place to drag reaches, and how far
  /// into the bar at most.
  static const out = 16.0;
  static const into = 12.0;

  @override
  Widget build(BuildContext context) => Center(
    child: DecoratedBox(
      decoration: BoxDecoration(
        // Bars are light in both themes: white, ringed in their ink.
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: barInk, width: 2.5),
        boxShadow: const [BoxShadow(blurRadius: 3, color: Color(0x40000000))],
      ),
      child: const SizedBox.square(dimension: size),
    ),
  );
}

/// A date bar inside a [ChartBoard] row: [start]..[end] (dates, both
/// included), on the same day cells as the background. Held and dragged
/// (a mouse just drags) it moves ([onMoved]); its two ends move alone by
/// their circles ([onDates]). While dragging, only the board's preview
/// layer redraws, and the new dates are told once, on release.
class ChartBar extends StatefulWidget {
  const ChartBar({
    super.key,
    required this.window,
    required this.start,
    required this.end,
    required this.color,
    this.stage,
    this.label,
    this.hint,
    this.track = 0,
    this.tracks = 1,
    this.textColor,
    this.onDates,
    this.onMoved,
    this.movesRows = false,
    this.clashes,
    this.picked = false,
    this.faded = false,
    this.done = false,
    this.outline,
    this.onTap,
  });

  /// A tap anywhere on the bar; null: taps pass through.
  final VoidCallback? onTap;

  /// Its card is open, or picked: ringed, its ends' circles out.
  final bool picked;

  /// A border round the bar (e.g. red for work past the lanes).
  final Color? outline;

  /// The days the row shows. The bar follows it by layout alone: a
  /// scroll of the dates moves it and rebuilds nothing (only a bar
  /// crossing an edge in sight rebuilds its face, cut there).
  final ValueListenable<ChartWindow> window;
  final DateTime start;
  final DateTime end;
  final Color color;

  /// The stage's name, first on the bar and bold (every bar, 유저
  /// 2026-11-29); kept to the last when the bar is tight.
  final String? stage;

  /// More words after [stage].
  final String? label;

  /// The bar's whole words (stage, card, count, dates, length), shown
  /// whenever a mouse rests on it — cut or not (유저 2026-11-30). Hover
  /// only: a touch's hold carries the bar.
  final String? hint;

  /// Its track of [tracks] when bars sharing the row overlap ([rowTracks]):
  /// the row's height is shared, the bar thinner; 1 track is the whole row.
  final int track;
  final int tracks;

  /// The gap between tracks.
  static const trackGap = 2.0;

  /// The bar's height on its track.
  double get height => tracks <= 1
      ? ChartBoard.barHeight
      : (ChartBoard.barHeight - trackGap * (tracks - 1)) / tracks;
  final Color? textColor;
  final bool faded;

  /// Its work is done: the done mark leads the bar, whose colour stays.
  final bool done;

  /// The done mark's size on a wide bar, and the gap after it.
  static const markSize = 15.0;
  static const markGap = 4.0;

  /// New (start, end) after an end's drag; null makes the ends fixed.
  final void Function(DateTime start, DateTime end)? onDates;

  /// New (start, end) after the bar was carried, and the row
  /// ([ChartBoard.rowTag]) it was let go over; null keeps it in place.
  final void Function(DateTime start, DateTime end, int? row)? onMoved;

  /// Carried, it can go to another row.
  final bool movesRows;

  /// Whether it could not lie on [row] with those dates: its landing is
  /// then ringed red, before it is let go.
  final bool Function(DateTime start, DateTime end, int row)? clashes;

  @override
  State<ChartBar> createState() => _ChartBarState();
}

class _ChartBarState extends State<ChartBar> {
  BarEdge? _edge;
  double _dx = 0;
  double _from = 0;
  double _dayWidth = 1;

  /// The row under the bar while it is carried.
  ({int row, Rect rect})? _over;

  /// A mouse rests on it.
  bool _hover = false;

  /// The row's width at the last layout ([_BarPlace]).
  double _rowWidth = 0;

  /// Where a drag just put the bar: drawn there at once, until the
  /// document answers with its new dates (or, the write refused, a
  /// moment passes).
  (DateTime, DateTime)? _landed;
  Timer? _landedFor;

  DateTime get _start => _landed?.$1 ?? widget.start;
  DateTime get _end => _landed?.$2 ?? widget.end;

  void _land(DateTime s, DateTime e) {
    _landed = (s, e);
    _landedFor?.cancel();
    _landedFor = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(_unland);
    });
  }

  void _unland() {
    _landedFor?.cancel();
    _landedFor = null;
    _landed = null;
    _forget();
  }

  // The bar's drags are its own, not its circles' or its face's: those
  // come and go with the mouse, the card and the days in sight, and a
  // drag goes on to its end without them.
  late final _endDrags = {
    for (final edge in [BarEdge.start, BarEdge.end])
      // The date area's own quick drag, so the circle (deeper, so first
      // to see each move) wins the gesture over it; measured from where
      // the finger went down.
      edge: QuickHorizontalDrag(debugOwner: this)
        ..dragStartBehavior = DragStartBehavior.down
        ..onStart = ((d) => _take(edge, d.globalPosition.dx))
        ..onUpdate = ((d) => _carry(d.globalPosition.dx))
        ..onEnd = ((_) => _drop())
        ..onCancel = _letGo,
  };
  late final _wholeDrag = HoldDrag(debugOwner: this)
    ..onStart = ((at) => _take(BarEdge.whole, at.dx))
    ..onMove = ((at) {
      if (widget.movesRows) _over = ChartBoard.rowAt(context, at) ?? _over;
      _carry(at.dx);
    })
    ..onDrop = _drop
    ..onCancel = _letGo;

  @override
  void dispose() {
    for (final d in _endDrags.values) {
      d.dispose();
    }
    _wholeDrag.dispose();
    _landedFor?.cancel();
    super.dispose();
  }

  ValueListenable<double>? get _slide =>
      context.getInheritedWidgetOfExactType<_SlideScope>()?.slide;

  /// Where the bar lies now on a row [rowWidth] wide: its part in sight
  /// ([from]..[to]; an end past the days in sight is cut — the bar goes
  /// on in the next days or band) and the day's width.
  ({double from, double to, bool cutStart, bool cutEnd, double dw}) _lie([
    double? rowWidth,
  ]) {
    final window = widget.window.value;
    final row = rowWidth ?? _rowWidth;
    final dw = row / window.days;
    final s = dateOf(_start);
    final e = dateOf(_end);
    final left = window.indexOf(s) * dw;
    final width = (e.difference(s).inDays + 1) * dw;
    // The edges in sight move with the part-day slide.
    final slide = _slide;
    final lo = slide == null ? 0.0 : slide.value * dw;
    final hi = slide == null ? row : window.across * dw + lo;
    final from = left < lo ? lo : left;
    final to = left + width > hi ? hi : left + width;
    return (
      from: from,
      to: to,
      cutStart: left < lo - 0.5,
      cutEnd: left + width > hi + 0.5,
      dw: dw,
    );
  }

  (DateTime, DateTime) _dates() {
    final s = dateOf(widget.start);
    final e = dateOf(widget.end);
    if (_edge == null) return (s, e);
    final d = Duration(days: (_dx / _dayWidth).round());
    return switch (_edge!) {
      BarEdge.start => (s.add(d).isAfter(e) ? e : s.add(d), e),
      BarEdge.end => (s, e.add(d).isBefore(s) ? s : e.add(d)),
      BarEdge.whole => (s.add(d), e.add(d)),
    };
  }

  /// Publishes where the bar would land to the board's preview layer.
  void _preview() {
    final box =
        context
            .findAncestorRenderObjectOfType<
              RenderCustomSingleChildLayoutBox
            >() ??
        context.findRenderObject() as RenderBox?;
    if (box is! RenderBox) return;
    final (s, e) = _dates();
    final left = widget.window.value.indexOf(s) * _dayWidth;
    final width = (e.difference(s).inDays + 1) * _dayWidth;
    final origin = box.localToGlobal(Offset.zero);
    final over = _over;
    _DragScope.of(context)?.show(
      context,
      ChartDrag(
        Rect.fromLTWH(
          origin.dx + left,
          (over?.rect.top ?? origin.dy) + ChartBoard.barTop,
          width,
          ChartBoard.barHeight,
        ),
        widget.color,
        text: chartDaysText(s, e),
        clash: over != null && (widget.clashes?.call(s, e, over.row) ?? false),
      ),
    );
  }

  void _endPreview() => _DragScope.of(context)?.clear();

  void _take(BarEdge edge, double x) {
    setState(() => _edge = edge);
    _from = x;
    _dx = 0;
    _over = null;
    _preview();
  }

  // No rebuild: only the preview layer redraws.
  void _carry(double x) {
    _dx = x - _from;
    _preview();
  }

  void _drop() {
    final (s, e) = _dates();
    final edge = _edge;
    final row = _over?.row;
    final moved = s != dateOf(widget.start) || e != dateOf(widget.end);
    _endPreview();
    setState(() {
      _edge = null;
      _over = null;
      _forget();
      if (moved) _land(s, e);
    });
    if (edge == BarEdge.whole) {
      if (moved || row != null) widget.onMoved?.call(s, e, row);
    } else if (moved) {
      widget.onDates?.call(s, e);
    }
  }

  void _letGo() {
    if (_edge == null) return;
    _endPreview();
    setState(() {
      _edge = null;
      _over = null;
    });
  }

  Widget _handle(BarEdge edge) => Listener(
    key: Key('bar-${edge.name}'),
    behavior: HitTestBehavior.opaque,
    onPointerDown: _endDrags[edge]!.addPointer,
    child: const MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: BarEnd(),
    ),
  );

  /// The bar's part in sight, [span] wide, an end past the days in
  /// sight cut.
  Widget _inner(double span, bool cutStart, bool cutEnd) {
    if (span <= 0) return const SizedBox.shrink();
    // Its length (「2주 2일」; none for one day) always shows (유저
    // 2026-11-30: after the stage, before the other words): at the bar's
    // right end, or beside it when the bar is too short for both.
    final length = chartLengthText(_start, _end);
    const lengthStyle = TextStyle(fontSize: 10, height: 1);
    final lengthWidth = length == null
        ? 0.0
        : _lengthWidth ??= widestText(context, [length], lengthStyle);
    final pad = span >= 36 ? 7.0 : (span >= 14 ? 2.0 : 0.0);
    // The done mark is on every done bar, smaller on a thin or short one.
    final mark = widget.done
        ? math.max(
            0.0,
            math.min(
              ChartBar.markSize,
              math.min(span - 2 * pad, widget.height - 2),
            ),
          )
        : 0.0;
    final marked = mark > 0 ? mark + ChartBar.markGap : 0.0;
    final lengthIn =
        length != null && span >= lengthWidth + 2 * pad + 26 + marked;
    final lengthOut = length != null && !lengthIn && !cutEnd;
    final labelled = span >= minLabel;
    final ends =
        widget.onDates != null &&
        (widget.picked ||
            _hover ||
            _edge == BarEdge.start ||
            _edge == BarEdge.end);
    // The face is built once a shape: a scroll that only widens or
    // narrows the part in sight lays the same widgets out again.
    final shape = (
      pad,
      mark,
      cutStart,
      cutEnd,
      labelled,
      lengthIn,
      lengthOut,
      ends,
      span < BarEnd.into * 3 ? span : 0,
      _edge,
    );
    if (_built case (final Object of, final Widget face) when of == shape) {
      return face;
    }
    final ink = widget.textColor ?? Theme.of(context).colorScheme.onSurface;
    const r = Radius.circular(7);
    final coloured = DecoratedBox(
      key: const Key('bar-face'),
      decoration: BoxDecoration(
        color: widget.color,
        // A cut end is square: the bar goes on past it.
        borderRadius: BorderRadius.horizontal(
          left: cutStart ? Radius.zero : r,
          right: cutEnd ? Radius.zero : r,
        ),
        // A faint edge keeps near-white bars (LO) visible.
        border: widget.picked
            ? Border.all(color: barInk, width: 2)
            : widget.outline == null
            ? Border.all(color: barInk.withValues(alpha: 0.18))
            : Border.all(color: widget.outline!, width: 1.5),
      ),
      child: Row(
        children: [
          if (cutStart) CutMark(edge: BarEdge.start, ink: ink),
          if (mark > 0)
            Padding(
              padding: EdgeInsets.only(left: cutStart ? 0 : pad),
              child: DoneMark(
                key: const Key('bar-done'),
                size: mark,
                ink: barInk,
                check: Colors.white,
              ),
            ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                left: mark > 0 ? ChartBar.markGap : (cutStart ? 0 : pad),
                right: lengthIn || cutEnd ? 0 : pad,
              ),
              child: labelled ? _words() : null,
            ),
          ),
          if (lengthIn)
            Padding(
              padding: EdgeInsets.only(left: 4, right: cutEnd ? 0 : pad),
              child: Text(
                length,
                key: const Key('bar-length'),
                maxLines: 1,
                softWrap: false,
                style: lengthStyle.copyWith(color: ink),
              ),
            ),
          if (cutEnd) CutMark(edge: BarEdge.end, ink: ink),
        ],
      ),
    );
    Widget bar = Opacity(
      opacity: _edge != null ? 0.4 : (widget.faded ? 0.35 : 1),
      child: coloured,
    );
    if (widget.hint case final h?) {
      bar = Tooltip(
        key: const Key('bar-hint'),
        message: h,
        triggerMode: TooltipTriggerMode.manual,
        waitDuration: const Duration(milliseconds: 350),
        child: bar,
      );
    }
    if (widget.onTap case final tap?) {
      bar = GestureDetector(
        key: const Key('bar-tap'),
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        child: bar,
      );
    }
    if (widget.onMoved != null) {
      bar = Listener(
        key: const Key('bar-move'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: _wholeDrag.addPointer,
        child: bar,
      );
    }
    const out = BarEnd.out;
    // Into the bar no more than leaves its middle to be held.
    final into = span / 3 < BarEnd.into ? span / 3 : BarEnd.into;
    final built = Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(left: out, right: out, top: 0, bottom: 0, child: bar),
        if (lengthOut)
          // Just past the bar's right end, whatever its width, as wide
          // as its own words.
          Positioned(
            right: 0,
            width: ends ? 0 : out - 3,
            top: 0,
            bottom: 0,
            child: OverflowBox(
              alignment: Alignment.centerLeft,
              minWidth: 0,
              maxWidth: double.infinity,
              child: Align(
                widthFactor: 1,
                alignment: Alignment.centerLeft,
                child: Text(
                  length,
                  key: const Key('bar-length'),
                  maxLines: 1,
                  softWrap: false,
                  style: lengthStyle.copyWith(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        if (ends && !cutStart)
          Positioned(
            left: 0,
            width: out + into,
            top: 0,
            bottom: 0,
            child: Transform.translate(
              offset: Offset((out - into) / 2, 0),
              transformHitTests: false,
              child: _handle(BarEdge.start),
            ),
          ),
        if (ends && !cutEnd)
          Positioned(
            right: 0,
            width: out + into,
            top: 0,
            bottom: 0,
            child: Transform.translate(
              offset: Offset(-(out - into) / 2, 0),
              transformHitTests: false,
              child: _handle(BarEdge.end),
            ),
          ),
      ],
    );
    final face = widget.onDates == null
        ? built
        : MouseRegion(
            opaque: false,
            hitTestBehavior: HitTestBehavior.deferToChild,
            onEnter: (e) => _hovered(true),
            onExit: (e) => _hovered(false),
            child: built,
          );
    _built = (shape, face);
    return face;
  }

  void _hovered(bool on) {
    if (on != _hover && mounted) setState(() => _hover = on);
  }

  /// On a tight bar the words are cut from the right, never squeezed
  /// (관제 2026-12-02) — the stage name first, so it stays; the whole
  /// words are the bar's hint.
  Widget? _words() => widget.stage == null && widget.label == null
      ? null
      : FitText.rich(
          TextSpan(
            children: [
              if (widget.stage case final st?)
                TextSpan(
                  text: st,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              if (widget.label case final l?)
                TextSpan(text: widget.stage == null ? l : '  $l'),
            ],
          ),
          tooltip: false,
          condense: false,
          // A thin track's words a little smaller, still there.
          style: TextStyle(
            fontSize: widget.tracks > 1 ? 9.5 : 12,
            height: widget.tracks > 1 ? 1.0 : null,
            color: widget.textColor,
          ),
        );

  /// The least width a bar needs to show its label.
  static const minLabel = 8.0;

  /// The last face built and the shape it was built for; the length's
  /// measured width. Dropped when the bar or its surroundings change.
  (Object, Widget)? _built;
  double? _lengthWidth;

  void _forget() {
    _built = null;
    _lengthWidth = null;
  }

  @override
  void didUpdateWidget(ChartBar old) {
    super.didUpdateWidget(old);
    _forget();
    if (old.start != widget.start || old.end != widget.end) _unland();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _forget();
  }

  @override
  Widget build(BuildContext context) {
    ChartPaints.barBuilds++;
    final slide = _slide;
    // Placed by layout from the window and the part-day slide: a scroll
    // lays the bar out again where it now lies; its face rebuilds only
    // when its width in sight changes (an edge crossing it).
    return CustomSingleChildLayout(
      delegate: _BarPlace(
        this,
        _start,
        _end,
        widget.track,
        widget.tracks,
        slide == null
            ? widget.window
            : Listenable.merge([widget.window, slide]),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final lie = _lie();
          return _inner(
            box.maxWidth - 2 * BarEnd.out,
            lie.cutStart,
            lie.cutEnd,
          );
        },
      ),
    );
  }
}

/// Places a bar's part in sight on its row, again whenever the days
/// move ([relayout]) — no rebuild.
class _BarPlace extends SingleChildLayoutDelegate {
  _BarPlace(
    this.bar,
    this.start,
    this.end,
    this.track,
    this.tracks,
    Listenable relayout,
  ) : super(relayout: relayout);

  final _ChartBarState bar;
  final DateTime start;
  final DateTime end;
  final int track;
  final int tracks;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    bar
      .._rowWidth = constraints.maxWidth
      .._dayWidth = constraints.maxWidth / bar.widget.window.value.days;
    final lie = bar._lie();
    final span = lie.to - lie.from;
    // Room past its ends for their circles.
    return BoxConstraints.tightFor(
      width: span > 0 ? span + 2 * BarEnd.out : 0,
      height: bar.widget.height,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    bar._lie(size.width).from - BarEnd.out,
    ChartBoard.barTop + track * (bar.widget.height + ChartBar.trackGap),
  );

  @override
  bool shouldRelayout(_BarPlace old) =>
      old.start != start ||
      old.end != end ||
      old.track != track ||
      old.tracks != tracks;
}

/// Where a bar is cut by its window's edge (it goes on in the next
/// window or month): a faint arrow that way.
class CutMark extends StatelessWidget {
  const CutMark({super.key, required this.edge, required this.ink});

  final BarEdge edge;
  final Color ink;

  @override
  Widget build(BuildContext context) => Flexible(
    child: ClipRect(
      child: Icon(
        key: Key('bar-cut-${edge.name}'),
        edge == BarEdge.start ? Icons.chevron_left : Icons.chevron_right,
        size: 13,
        color: ink.withValues(alpha: 0.55),
      ),
    ),
  );
}

/// A thin line under a row's bar from [start] to [end]: the user's own
/// plan beneath the production's dates.
class ChartPlanLine extends StatelessWidget {
  const ChartPlanLine({
    super.key,
    required this.window,
    required this.start,
    required this.end,
  });

  final ValueListenable<ChartWindow> window;
  final DateTime start;
  final DateTime end;

  static const height = 3.0;

  @override
  Widget build(BuildContext context) => CustomSingleChildLayout(
    delegate: _LinePlace(window, start, end),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurface,
        borderRadius: BorderRadius.circular(height / 2),
      ),
    ),
  );
}

class _LinePlace extends SingleChildLayoutDelegate {
  _LinePlace(this.window, this.start, this.end) : super(relayout: window);

  final ValueListenable<ChartWindow> window;
  final DateTime start;
  final DateTime end;

  (double, double) _lie(double width) {
    final w = window.value;
    final dw = width / w.days;
    double at(int i) => (i * dw).clamp(0.0, width);
    return (at(w.indexOf(start)), at(w.indexOf(end) + 1));
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final (a, b) = _lie(constraints.maxWidth);
    return BoxConstraints.tightFor(
      width: b > a ? b - a : 0,
      height: ChartPlanLine.height,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    _lie(size.width).$1,
    ChartBoard.barTop + ChartBoard.barHeight + 1.5,
  );

  @override
  bool shouldRelayout(_LinePlace old) =>
      old.window != window || old.start != start || old.end != end;
}

/// Something placed in one day's cell of a row, at bar height (an
/// event's mark); nothing when the day is out of the window.
class ChartDayBox extends StatelessWidget {
  const ChartDayBox({
    super.key,
    required this.window,
    required this.day,
    required this.child,
    this.minWidth = 0,
  });

  /// The row's days, followed by layout alone (as [ChartBar]).
  final ValueListenable<ChartWindow> window;
  final DateTime day;
  final Widget child;

  /// At least this wide, running on over the next days (a title to read).
  final double minWidth;

  @override
  Widget build(BuildContext context) => CustomSingleChildLayout(
    delegate: _DayPlace(window, day, minWidth),
    child: child,
  );
}

/// Places a day's box on its row, again whenever the days move.
class _DayPlace extends SingleChildLayoutDelegate {
  _DayPlace(this.window, this.day, this.minWidth) : super(relayout: window);

  final ValueListenable<ChartWindow> window;
  final DateTime day;
  final double minWidth;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final w = window.value;
    final i = w.indexOf(day);
    if (i < 0 || i >= w.days) return BoxConstraints.tight(Size.zero);
    final dw = constraints.maxWidth / w.days;
    return BoxConstraints.tightFor(
      width: (dw > minWidth ? dw : minWidth).clamp(
        0.0,
        constraints.maxWidth - i * dw,
      ),
      height: ChartBoard.barHeight,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final w = window.value;
    return Offset(w.indexOf(day) * size.width / w.days, ChartBoard.barTop);
  }

  @override
  bool shouldRelayout(_DayPlace old) =>
      old.window != window || old.day != day || old.minWidth != minWidth;
}
