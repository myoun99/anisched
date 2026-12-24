import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'theme.dart';

/// A row of chips or buttons that slides sideways when it does not fit,
/// with no scrollbar under it (vertical lists and charts keep theirs).
/// Every such row in the app is this one widget, and every pointer moves
/// it (유저 2026-11-29, a PC with a pen): a finger, a mouse or a pen
/// drags it, a mouse wheel turns it sideways, and while it overflows its
/// ends fade with a small ‹ › that slides it a screen at a time.
class SlidingRow extends StatefulWidget {
  const SlidingRow({
    super.key,
    required this.children,
    this.spacing = 6,
    this.crossAxisAlignment = CrossAxisAlignment.center,
    this.alignEnd = false,
  });

  /// When everything fits, sit at the right end (tools: 유저 2026-11-28);
  /// past that the row slides as usual.
  final bool alignEnd;

  final List<Widget> children;
  final double spacing;
  final CrossAxisAlignment crossAxisAlignment;

  /// Every kind of pointer drags the row.
  static const dragDevices = {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.trackpad,
  };

  /// How wide the faded ends are.
  static const fade = 24.0;

  @override
  State<SlidingRow> createState() => _SlidingRowState();
}

class _SlidingRowState extends State<SlidingRow> {
  final _scroll = ScrollController();

  /// The row keeps its place when its faded ends come or go around it.
  final _row = GlobalKey();

  /// Which ends have more past them: (before, after).
  var _more = (false, false);

  @override
  void initState() {
    super.initState();
    _later();
  }

  @override
  void didUpdateWidget(SlidingRow old) {
    super.didUpdateWidget(old);
    _later();
  }

  void _later() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _measure();
  });

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _measure() {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    final more = (p.pixels > 0.5, p.pixels < p.maxScrollExtent - 0.5);
    if (more != _more) setState(() => _more = more);
  }

  /// A wheel turned over the row moves it sideways (a vertical turn too:
  /// a mouse has no other); claimed, so the page under it stays put.
  void _wheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || !_scroll.hasClients) return;
    final p = _scroll.position;
    if (p.maxScrollExtent <= 0) return;
    final d = e.scrollDelta.dx.abs() > e.scrollDelta.dy.abs()
        ? e.scrollDelta.dx
        : e.scrollDelta.dy;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      _scroll.jumpTo((p.pixels + d).clamp(0.0, p.maxScrollExtent));
    });
  }

  /// ‹ or ›: a screen's width, less a little to keep one item in view.
  void _page(int dir) {
    final p = _scroll.position;
    final to = (p.pixels + dir * (p.viewportDimension - 2 * SlidingRow.fade))
        .clamp(0.0, p.maxScrollExtent);
    _scroll.animateTo(
      to,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final row = NotificationListener<ScrollMetricsNotification>(
        key: _row,
        onNotification: (_) {
          _later();
          return false;
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: (_) {
            _measure();
            return false;
          },
          child: Listener(
            onPointerSignal: _wheel,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                scrollbars: false,
                dragDevices: SlidingRow.dragDevices,
              ),
              child: SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: widget.alignEnd ? box.maxWidth : 0,
                  ),
                  child: Row(
                    spacing: widget.spacing,
                    mainAxisAlignment: widget.alignEnd
                        ? MainAxisAlignment.end
                        : MainAxisAlignment.start,
                    crossAxisAlignment: widget.crossAxisAlignment,
                    children: widget.children,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final (before, after) = _more;
      if (!before && !after) return row;
      // The ends fade out where more of the row goes on.
      final faded = ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) {
          final f = (SlidingRow.fade / rect.width).clamp(0.0, 0.5);
          return LinearGradient(
            colors: [
              if (before) Colors.transparent else Colors.black,
              Colors.black,
              Colors.black,
              if (after) Colors.transparent else Colors.black,
            ],
            stops: [0, f, 1 - f, 1],
          ).createShader(rect);
        },
        child: row,
      );
      return Stack(
        children: [
          faded,
          if (before)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: _Arrow(
                key: const Key('slide-back'),
                icon: Icons.chevron_left,
                onTap: () => _page(-1),
              ),
            ),
          if (after)
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              child: _Arrow(
                key: const Key('slide-on'),
                icon: Icons.chevron_right,
                onTap: () => _page(1),
              ),
            ),
        ],
      );
    },
  );
}

/// A small round ‹ or › over a faded end.
class _Arrow extends StatelessWidget {
  const _Arrow({super.key, required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Center(
      child: Material(
        color: c.panel,
        shape: CircleBorder(side: BorderSide(color: c.line)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Icon(icon, size: 16, color: c.muted),
          ),
        ),
      ),
    );
  }
}
