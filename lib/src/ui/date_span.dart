import 'package:flutter/material.dart';

import 'fit_text.dart';
import 'format.dart' show spanLengthText;
import 'theme.dart';
import 'widgets.dart';

/// Two dates as one span: a word before it (「스케줄」, 「작업 예정」), then
/// one pill holding [start] → [end], the start on the left, and [trailing]
/// after the end (the deadline's round). Each date is its own button
/// (given here). One widget for every unit's details and the register
/// screen's stage rows.
class DateSpanPill extends StatelessWidget {
  const DateSpanPill({
    super.key,
    required this.label,
    required this.start,
    required this.end,
    this.trailing = const [],
    this.labelWidth,
    this.length,
  });

  /// The stretch's length at the row's right end (「2주2일」,
  /// [spanLengthText] — the bars' words); null for none.
  final String? length;

  final String label;

  /// The head's width, to line up pills stacked on rows ([headWidth]);
  /// null: as wide as its text.
  final double? labelWidth;

  static const _headStyle = TextStyle(fontSize: 12);

  /// The width the widest of [labels] needs as a head.
  static double headWidth(BuildContext context, List<String> labels) =>
      widestText(context, labels, _headStyle);

  final Widget start;
  final Widget end;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Row(
      spacing: 6,
      children: [
        SizedBox(
          width: labelWidth,
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: _headStyle.copyWith(color: c.muted),
          ),
        ),
        // The pill from the left; on the narrowest phones it shrinks a
        // little rather than spill. The length keeps the row's right end.
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: PillBox(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6,
                  children: [
                    start,
                    Icon(Icons.arrow_forward, size: 13, color: c.muted),
                    end,
                    ...trailing,
                  ],
                ),
              ),
            ),
          ),
        ),
        if (length case final l?)
          Text(
            l,
            key: const Key('span-length'),
            style: TextStyle(fontSize: 11, color: c.muted),
          ),
      ],
    );
  }
}
