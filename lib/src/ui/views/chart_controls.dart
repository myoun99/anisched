// Moving the days: the viewport's drags, wheel and keys, the head's
// today.
part of 'chart.dart';

/// Lets the date area be dragged sideways (empty space only: bars keep
/// their own drags), scrolled with a wheel or trackpad, and zoomed with a
/// pinch or Ctrl + wheel. Updates [chartView] by the pixel — no stepping
/// a day at a time — and a flick carries on as a list's does (the
/// platform's own scroll physics); a touch stops it. The chart redraws
/// only the days in view.
class ChartViewport extends StatefulWidget {
  const ChartViewport({
    super.key,
    required this.days,
    required this.labelWidth,
    this.share = 1,
    required this.child,
  });

  /// Days in view now (for the pixel-to-day scale).
  final int days;

  /// How much of them is in sight (a card open over the rest).
  final double share;

  /// Width left of the dates (row labels), not part of the scale.
  final double labelWidth;
  final Widget child;

  @override
  State<ChartViewport> createState() => _ChartViewportState();
}

class _ChartViewportState extends State<ChartViewport>
    with SingleTickerProviderStateMixin {
  /// The width [ChartViewport.days] take, in sight or not.
  double _width = 1;
  late final _fling = AnimationController.unbounded(vsync: this)
    ..addListener(_flingTick);
  double _flung = 0;
  final _pointers = <int, Offset>{};
  double? _pinchStart;
  int _pinchDays = 0;

  double get _dayWidth => _width / widget.days;

  /// Space held (desktop): a drag anywhere pans, bars included.
  bool _space = false;

  bool _onKey(KeyEvent e) {
    if (e.logicalKey != LogicalKeyboardKey.space) return false;
    final down = e is! KeyUpEvent;
    if (down != _space && mounted) setState(() => _space = down);
    return false;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _fling.dispose();
    super.dispose();
  }

  void _pan(double dx) {
    if (dx == 0) return;
    chartView.value = chartView.value.scrolled(-dx / _dayWidth);
  }

  /// Carries a flick on: the platform's scroll physics over an endless
  /// extent, its offset fed to [_pan] frame by frame.
  void _flingFrom(double velocity) {
    final physics = ScrollConfiguration.of(context).getScrollPhysics(context);
    final sim = physics.createBallisticSimulation(
      FixedScrollMetrics(
        minScrollExtent: double.negativeInfinity,
        maxScrollExtent: double.infinity,
        pixels: 0,
        viewportDimension: _width,
        axisDirection: AxisDirection.right,
        devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      ),
      -velocity,
    );
    if (sim == null) return;
    _flung = 0;
    _fling.animateWith(sim);
  }

  void _flingTick() {
    final v = _fling.value;
    _pan(-(v - _flung));
    _flung = v;
  }

  void _zoomTo(double factor) {
    final days = (_pinchDays / factor).round();
    if (days == widget.days) return;
    chartView.value = chartView.value.zoomedAt(
      days,
      current: widget.days,
      at: _share(_pointers.values.map((p) => p.dx).reduce((a, b) => a + b) / 2),
    );
  }

  /// How far across the days [x] (on the screen) lies, 0 to 1.
  double _share(double x) {
    final box = context.findRenderObject()! as RenderBox;
    final at = box.globalToLocal(Offset(x, 0)).dx - widget.labelWidth;
    return (at / _width).clamp(0.0, 1.0);
  }

  double _spread() {
    final p = _pointers.values.toList();
    return (p[0] - p[1]).distance;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        _width = ((box.maxWidth - widget.labelWidth) / widget.share).clamp(
          1,
          double.infinity,
        );
        return Listener(
          onPointerDown: (e) {
            _fling.stop();
            _pointers[e.pointer] = e.position;
            if (_pointers.length == 2) {
              _pinchStart = _spread();
              _pinchDays = widget.days;
            }
          },
          onPointerMove: (e) {
            if (_space && e.buttons & kPrimaryButton != 0) {
              _pan(e.delta.dx);
              return;
            }
            if (!_pointers.containsKey(e.pointer)) return;
            _pointers[e.pointer] = e.position;
            final start = _pinchStart;
            if (_pointers.length == 2 && start != null && start > 0) {
              _zoomTo(_spread() / start);
            }
          },
          onPointerUp: (e) {
            _pointers.remove(e.pointer);
            if (_pointers.length < 2) _pinchStart = null;
          },
          onPointerCancel: (e) {
            _pointers.remove(e.pointer);
            if (_pointers.length < 2) _pinchStart = null;
          },
          onPointerSignal: (e) {
            if (e is! PointerScrollEvent) return;
            final keys = HardwareKeyboard.instance;
            if (keys.isControlPressed || keys.isMetaPressed) {
              chartView.value = chartView.value.stepped(
                widget.days,
                zoomIn: e.scrollDelta.dy < 0,
                at: _share(e.position.dx),
              );
            } else if (e.scrollDelta.dx != 0 || keys.isShiftPressed) {
              final d = e.scrollDelta.dx != 0
                  ? e.scrollDelta.dx
                  : e.scrollDelta.dy;
              _pan(-d);
            }
          },
          child: quickHorizontalDrag(
            behavior: HitTestBehavior.translucent,
            calmBefore: widget.labelWidth,
            onUpdate: (d) {
              if (_pointers.length < 2 && !_space) _pan(d.delta.dx);
            },
            onEnd: (d) {
              if (_pointers.isEmpty && !_space) {
                _flingFrom(d.velocity.pixelsPerSecond.dx);
              }
            },
            child: MouseRegion(
              cursor: _space ? SystemMouseCursors.grab : MouseCursor.defer,
              child: IgnorePointer(ignoring: _space, child: widget.child),
            ),
          ),
        );
      },
    );
  }
}

/// The head's 「오늘」: back to today (the days in view kept) — a leaf of a
/// calendar with today's date on it, as wide in every language. Nothing
/// in a banded view, which starts at this month.
class TodayButton extends StatelessWidget {
  const TodayButton({super.key, required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ChartPeriod>(
    valueListenable: chartPeriod,
    builder: (context, span, _) => span != ChartPeriod.running
        ? const SizedBox.shrink()
        : HeadButton(
            key: const Key('chart-today'),
            icon: Icons.calendar_today_outlined,
            inside: '${now.toLocal().day}',
            word: S.today.t,
            onTap: () =>
                chartView.value = ChartView(days: chartView.value.days),
          ),
  );
}
