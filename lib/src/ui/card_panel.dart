import 'package:flutter/material.dart';

import '../models/progress.dart';
import 'part_line.dart';
import 'theme.dart';

/// The opened card: its head (the list's own line, a tap closes) and its
/// details, in the frame's one place for it — under the screen standing,
/// beside it lying ([AppFrame]).
class CardPanel extends StatelessWidget {
  const CardPanel({
    super.key,
    required this.group,
    required this.now,
    required this.wiring,
    required this.onClose,
    required this.beside,
  });

  final PartGroup group;
  final DateTime now;
  final UnitWiring wiring;
  final VoidCallback onClose;

  /// Beside the screen (its line on the left), else under it.
  final bool beside;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final g = group;
    final side = BorderSide(color: c.line);
    return DecoratedBox(
      key: const Key('card-panel'),
      decoration: BoxDecoration(
        color: c.panel,
        border: beside ? Border(left: side) : Border(top: side),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PartLine(
            group: g,
            now: now,
            dayStartMinutes: 0,
            alone: true,
            expanded: true,
            selected: false,
            signals: wiring.signals[g.key],
            onDue: wiring.onDue == null ? null : (d) => wiring.onDue!(g, d),
            onTap: onClose,
          ),
          Expanded(
            child: SingleChildScrollView(
              child: wiring.details(g, client: true),
            ),
          ),
        ],
      ),
    );
  }
}
