// A bar: its face, grips, cut ends; things placed on a day of a row.
part of 'chart.dart';

/// Which end of a bar a drag moves.
enum BarEdge {
  start,
  end,

  /// Both ends together: the bar moves, its length kept.
  whole,
}

/// A bar's grip: a small square of another colour in a corner of the bar,
/// rounded on that corner only, the whole of it the place to drag. The
/// bar's height is three rows — top, label, bottom — and grips sit only
/// in the top and bottom rows: the start 〈 at the bottom left, the end 〉
/// at the top right, the move ⋮⋮ (the row grip's mark) at the top left. Only bars whose dates can be dragged
/// have them ([ChartBar.onDates]).
class BarGrip extends StatelessWidget {
  const BarGrip({
    super.key,
    required this.edge,
    required this.ink,
    this.width = maxWidth,
  });

  final BarEdge edge;

  /// The bar's ink: the grip's border and arrow.
  final Color ink;

  /// The grip's width, which is also its drag area.
  final double width;

  /// A grip's width, whatever the zoom (a bar narrower than this gives
  /// it all its width): its height is a third of the bar's.
  static const maxWidth = 16.0;

  /// The least width a bar needs to show its label.
  static const minLabel = 8.0;

  /// A grip's height: the bar's top or bottom row.
  static const height = ChartBoard.barHeight / 3;

  @override
  Widget build(BuildContext context) {
    const r = Radius.circular(4);
    return SizedBox(
      width: width,
      child: DecoratedBox(
        // Bars are light in both themes: a near-white face reads on them.
        decoration: BoxDecoration(
          color: const Color(0xF2FFFFFF),
          border: Border.all(color: ink.withValues(alpha: 0.55)),
          borderRadius: switch (edge) {
            BarEdge.start => const BorderRadius.only(bottomLeft: r),
            BarEdge.end => const BorderRadius.only(topRight: r),
            BarEdge.whole => const BorderRadius.only(topLeft: r),
          },
        ),
        child: Center(
          child: Icon(
            switch (edge) {
              BarEdge.start => Icons.chevron_left,
              BarEdge.end => Icons.chevron_right,
              BarEdge.whole => Icons.drag_indicator,
            },
            size: 12,
            color: ink,
          ),
        ),
      ),
    );
  }
}

/// A date bar inside a [ChartBoard] row: [start]..[end] (days, both
/// included), on the same day cells as the background. Its two ends can
/// be dragged; while dragging, only the board's preview layer redraws,
/// and the new dates are reported once on release through [onDates].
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
    this.faded = false,
    this.wrapBody,
    this.outline,
    this.onTap,
    this.onLongPressDay,
  });

  /// A long press on the bar, with the day under the finger (an event
  /// for this bar's card there); null: none.
  final ValueChanged<DateTime>? onLongPressDay;

  /// A tap anywhere on the drawn bar — face, label, grips — (grips keep
  /// only their drag); null: taps pass through.
  final VoidCallback? onTap;

  /// A border round the bar (e.g. red for work past the lanes).
  final Color? outline;

  final ChartWindow window;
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
  /// only: a touch's long press stays the bar's own.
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

  /// Wraps the bar's face (between its edge handles), e.g. to make it a
  /// drag source.
  final Widget Function(Widget face)? wrapBody;

  /// New (start, end) after an edge drag; null makes the ends fixed.
  final void Function(DateTime start, DateTime end)? onDates;

  @override
  State<ChartBar> createState() => _ChartBarState();
}

class _ChartBarState extends State<ChartBar> {
  BarEdge? _edge;
  double _dx = 0;
  double _from = 0;
  double _dayWidth = 1;

  (DateTime, DateTime) _dates() {
    final s = chartDay(widget.start);
    final e = chartDay(widget.end);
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
    final scope = context.getInheritedWidgetOfExactType<_DragScope>();
    final box = context.findRenderObject() as RenderBox?;
    if (scope == null || box == null) return;
    final (s, e) = _dates();
    final left = widget.window.indexOf(s) * _dayWidth;
    final width = (e.difference(s).inDays + 1) * _dayWidth;
    final origin = box.localToGlobal(Offset.zero);
    scope.drag.value = ChartDrag(
      Rect.fromLTWH(
        origin.dx + left,
        origin.dy + ChartBoard.barTop,
        width,
        ChartBoard.barHeight,
      ),
      widget.color,
    );
  }

  void _endPreview() {
    context.getInheritedWidgetOfExactType<_DragScope>()?.drag.value = null;
  }

  Color _ink(BuildContext context) =>
      widget.textColor ?? Theme.of(context).colorScheme.onSurface;

  // The date area's own quick drag, so the grip (deeper, so first to see
  // each move) wins the gesture over it; measured from where the finger
  // went down.
  Widget _handle(BarEdge edge, double width) => quickHorizontalDrag(
    key: Key(edge == BarEdge.whole ? 'bar-move' : 'bar-${edge.name}'),
    behavior: HitTestBehavior.opaque,
    onStart: (d) {
      setState(() => _edge = edge);
      _from = d.globalPosition.dx;
      _dx = 0;
      _preview();
    },
    onUpdate: (d) {
      // No rebuild: only the preview layer redraws.
      _dx = d.globalPosition.dx - _from;
      _preview();
    },
    onEnd: (_) {
      final (s, e) = _dates();
      _endPreview();
      setState(() => _edge = null);
      widget.onDates?.call(s, e);
    },
    onCancel: () {
      _endPreview();
      setState(() => _edge = null);
    },
    child: MouseRegion(
      cursor: edge == BarEdge.whole
          ? SystemMouseCursors.move
          : SystemMouseCursors.resizeLeftRight,
      child: BarGrip(edge: edge, width: width, ink: _ink(context)),
    ),
  );

  Widget _face({required bool label}) {
    // The label uses all the room it is given, no padding; tight bars
    // condense it (FitText). A bar that is a drag source keeps its long
    // press, so no tooltip there.
    final face = SizedBox.expand(
      child: Align(
        alignment: Alignment.centerLeft,
        child: !label || (widget.stage == null && widget.label == null)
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
                tooltip: widget.wrapBody == null && widget.hint == null,
                // A thin track's words a little smaller, still there.
                style: TextStyle(
                  fontSize: widget.tracks > 1 ? 9.5 : 11,
                  height: widget.tracks > 1 ? 1.0 : null,
                  color: widget.textColor,
                ),
              ),
      ),
    );
    return widget.wrapBody?.call(face) ?? face;
  }

  /// The bar over the days in sight, [lo]..[hi] (an end past them is cut:
  /// the bar goes on past the edge, in the next days or month), drawn
  /// from [left], [width] wide, days [dw] wide.
  Widget _place(double lo, double hi, double left, double width, double dw) {
    // The part in sight, lo..hi; an end past it is cut (the bar
    // goes on past the edge, in the next days or month).
    final from = left < lo ? lo : left;
    final to = left + width > hi ? hi : left + width;
    if (to <= from) return const SizedBox.shrink();
    final cutStart = left < lo - 0.5;
    final cutEnd = left + width > hi + 0.5;
    final grips = widget.onDates != null;
    final span = to - from;
    // A grip is a corner of the bar, inside it whatever its length
    // (Anicel's run edges), in its top or bottom third: the start at
    // the bottom left, the end at the top right, the move at the top
    // left. The label has the middle third, end to end, so no grip
    // ever covers it.
    final grip = span < BarGrip.maxWidth ? span : BarGrip.maxWidth;
    Widget? endOf(BarEdge edge, bool cut) => cut
        ? CutMark(edge: edge, width: grip, ink: _ink(context))
        : grips
        ? _handle(edge, grip)
        : null;
    final startEnd = endOf(BarEdge.start, cutStart);
    final endEnd = endOf(BarEdge.end, cutEnd);
    // The move grip: only with both ends in sight (a cut bar moves
    // from the window where it starts).
    final move = grips && !cutStart && !cutEnd && span >= 2 * grip
        ? _handle(BarEdge.whole, grip)
        : null;
    // A thin track's grips take its top and bottom halves (a third
    // would be too small to catch); its words start after them.
    final h = widget.height;
    final third = widget.tracks > 1 ? h / 2 : BarGrip.height;
    const r = Radius.circular(4);
    // Its length (「2주 2일」; none for one day) always shows (유저
    // 2026-11-30: after the stage, before the other words): in the
    // bottom right corner of a whole-row bar, at the right end of a thin
    // track, and beside the bar on its right when the bar is shorter
    // than the words.
    final length = spanLengthText(widget.start, widget.end);
    const lengthStyle = TextStyle(fontSize: 9, height: 1);
    final lengthWidth = length == null
        ? 0.0
        : widestText(context, [length], lengthStyle) + 6;
    final thin = widget.tracks > 1;
    final lengthIn =
        length != null &&
        lengthWidth <= span - (thin ? 2 * grip : (startEnd == null ? 0 : grip));
    final lengthOut = length != null && !lengthIn && !cutEnd;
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
        border: widget.outline == null
            ? Border.all(color: barInk.withValues(alpha: 0.18))
            : Border.all(color: widget.outline!, width: 1.5),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Padding(
            padding: EdgeInsets.only(
              left: thin && (startEnd != null || move != null) ? grip : 0,
              // A thin track's length sits at its right end: the words
              // stop before it.
              right: thin && lengthIn ? lengthWidth : 0,
            ),
            child: _face(label: span >= BarGrip.minLabel),
          ),
          if (lengthIn)
            Positioned(
              right: thin && endEnd != null ? grip + 1 : 3,
              bottom: thin ? 0 : 1,
              height: thin ? h : third,
              child: Align(
                alignment: thin ? Alignment.centerRight : Alignment.bottomRight,
                child: Text(
                  length,
                  key: const Key('bar-length'),
                  maxLines: 1,
                  softWrap: false,
                  style: lengthStyle.copyWith(color: _ink(context)),
                ),
              ),
            ),
          if (startEnd != null)
            Positioned(
              left: 0,
              bottom: 0,
              width: grip,
              height: third,
              child: startEnd,
            ),
          if (move != null)
            Positioned(
              left: 0,
              top: 0,
              width: grip,
              height: third,
              child: move,
            ),
          if (endEnd != null)
            Positioned(
              right: 0,
              top: 0,
              width: grip,
              height: third,
              child: endEnd,
            ),
        ],
      ),
    );
    final face = Opacity(
      opacity: _edge != null ? 0.4 : (widget.faded ? 0.35 : 1),
      child: coloured,
    );
    final bar = widget.hint == null
        ? face
        : Tooltip(
            key: const Key('bar-hint'),
            message: widget.hint,
            triggerMode: TooltipTriggerMode.manual,
            waitDuration: const Duration(milliseconds: 350),
            child: face,
          );
    final x0 = from;
    final press = widget.onLongPressDay;
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned(
          left: x0,
          width: span,
          top:
              ChartBoard.barTop +
              widget.track * (widget.height + ChartBar.trackGap),
          height: widget.height,
          child: widget.onTap == null && press == null
              ? bar
              : GestureDetector(
                  key: const Key('bar-tap'),
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onTap,
                  onLongPressStart: press == null
                      ? null
                      : (d) => press(
                          widget.window.dayAt(
                            ((x0 + d.localPosition.dx) / dw).floor(),
                          ),
                        ),
                  child: bar,
                ),
        ),
        if (lengthOut)
          Positioned(
            left: x0 + span + 3,
            top:
                ChartBoard.barTop +
                widget.track * (widget.height + ChartBar.trackGap),
            height: widget.height,
            child: Align(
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
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    ChartPaints.barBuilds++;
    return LayoutBuilder(
      builder: (context, box) {
        _dayWidth = box.maxWidth / widget.window.days;
        final dw = _dayWidth;
        final s = chartDay(widget.start);
        final e = chartDay(widget.end);
        final left = widget.window.indexOf(s) * dw;
        final width = (e.difference(s).inDays + 1) * dw;
        // The edges in sight move with the part-day slide: a bar that
        // reaches either one follows it frame by frame, the rest never.
        final slide = context
            .getInheritedWidgetOfExactType<_SlideScope>()
            ?.slide;
        final shown = widget.window.shown * dw;
        if (slide == null || (left >= dw && left + width <= shown)) {
          return _place(
            0,
            slide == null ? box.maxWidth : shown + dw,
            left,
            width,
            dw,
          );
        }
        return ValueListenableBuilder<double>(
          valueListenable: slide,
          builder: (context, f, _) =>
              _place(f * dw, shown + f * dw, left, width, dw),
        );
      },
    );
  }
}

/// Where a bar is cut by its window's edge (it goes on in the next
/// window or month): a faint ⋯ in place of that end's grip.
class CutMark extends StatelessWidget {
  const CutMark({
    super.key,
    required this.edge,
    required this.width,
    required this.ink,
  });

  final BarEdge edge;
  final double width;
  final Color ink;

  @override
  Widget build(BuildContext context) => SizedBox(
    key: Key('bar-cut-${edge.name}'),
    width: width,
    child: Center(
      child: Icon(
        Icons.more_horiz,
        size: 12,
        color: ink.withValues(alpha: 0.55),
      ),
    ),
  );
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
    this.onLongPressDay,
  });

  final ChartWindow window;
  final DateTime day;
  final Widget child;

  /// A long press on the box, with the day under the finger (the box can
  /// run over several): it lies over a bar, so the bar's own long press
  /// goes on through it.
  final ValueChanged<DateTime>? onLongPressDay;

  /// At least this wide, running on over the next days (a title to read).
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    final i = window.indexOf(day);
    if (i < 0 || i >= window.days) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final dw = box.maxWidth / window.days;
        final left = i * dw;
        final width = (dw > minWidth ? dw : minWidth).clamp(
          0.0,
          box.maxWidth - left,
        );
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: left,
              width: width,
              top: ChartBoard.barTop,
              height: ChartBoard.barHeight,
              child: switch (onLongPressDay) {
                null => child,
                final press => GestureDetector(
                  onLongPressStart: (d) => press(
                    window.dayAt(i + (d.localPosition.dx / dw).floor()),
                  ),
                  child: child,
                ),
              },
            ),
          ],
        );
      },
    );
  }
}
