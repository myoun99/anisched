/// What the views that open cards share: which one is open, and its row
/// kept in sight.
library;

import 'package:flutter/material.dart';

import '../controllers/chart_window.dart';

/// A view that opens cards: which one is open is [OpenCard]'s,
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

/// Scrolls [controller]'s rows just enough to have the one at [top] in
/// sight, clear of what floats [under] them, when it is named or the room
/// changes (its card opened under the rows).
class RowInSight extends StatefulWidget {
  const RowInSight({
    super.key,
    required this.top,
    required this.extent,
    required this.controller,
    required this.under,
    required this.child,
  });

  /// Null: none.
  final double? top;
  final double extent;
  final ScrollController controller;
  final double under;
  final Widget child;

  @override
  State<RowInSight> createState() => _RowInSightState();
}

class _RowInSightState extends State<RowInSight> {
  (double, double)? _kept;

  void _bring() {
    if (!mounted || !widget.controller.hasClients) return;
    final p = widget.controller.position;
    final top = widget.top;
    if (top == null) return;
    final room = p.viewportDimension - widget.under;
    final low = top + widget.extent - room;
    final to = p.pixels > top ? top : (p.pixels < low ? low : p.pixels);
    if (to != p.pixels) p.jumpTo(to.clamp(0.0, p.maxScrollExtent));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final now = switch (widget.top) {
        final r? => (r, box.maxHeight),
        null => null,
      };
      if (now != _kept) {
        _kept = now;
        if (now != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _bring());
        }
      }
      return widget.child;
    },
  );
}
