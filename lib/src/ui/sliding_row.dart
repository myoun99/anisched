import 'package:flutter/material.dart';

/// A row of chips or buttons the finger slides sideways when it does not
/// fit, with no scrollbar under it (vertical lists and charts keep
/// theirs). Every such row in the app is this one widget.
class SlidingRow extends StatelessWidget {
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

  @override
  Widget build(BuildContext context) {
    Widget slide(double minWidth) => ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: minWidth),
          child: Row(
            spacing: spacing,
            mainAxisAlignment: alignEnd
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            crossAxisAlignment: crossAxisAlignment,
            children: children,
          ),
        ),
      ),
    );
    if (!alignEnd) return slide(0);
    return LayoutBuilder(builder: (context, box) => slide(box.maxWidth));
  }
}
