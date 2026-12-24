import 'package:flutter/material.dart';

import '../models/progress.dart';
import 'app_window.dart';
import 'card_row.dart';
import 'format.dart';
import 'text/strings.dart';
import 'theme.dart';
import 'widgets.dart';

/// Asks which of [groups]: the [first] (no plan yet), then the rest with
/// work left, soonest deadline first.
Future<PartGroup?> pickCard(
  BuildContext context, {
  required String title,
  required List<PartGroup> first,
  required List<PartGroup> groups,
  required DateTime now,
}) {
  final rest = [
    for (final g in groups)
      if (g.live && !first.contains(g)) g,
  ]..sort(byDue);
  return showAppWindow<PartGroup>(
    context,
    title: title,
    list: (context) => ListView(
      shrinkWrap: true,
      padding: EdgeInsets.only(
        bottom: 12 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        for (final (word, cards) in [
          (S.unplannedN.f({'n': first.length}), first),
          (S.addSpan.t, rest),
        ])
          if (cards.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 4),
              child: Text(
                word,
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.of(context).muted,
                ),
              ),
            ),
            for (final g in cards)
              CardRow(
                key: Key('pick-card-${g.key}'),
                group: g,
                under: cutsLeftLabel(g),
                side: DueText(g.dueAt, g.status, now),
                onTap: () => Navigator.of(context).pop(g),
              ),
          ],
      ],
    ),
  );
}

/// Asks for one of [lines] by its word; the one [on] now is ticked.
Future<T?> pickLine<T>(
  BuildContext context, {
  required String title,
  required List<({T value, String word, bool on})> lines,
}) => showAppWindow<T>(
  context,
  title: title,
  builder: (context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (:value, :word, :on) in lines)
        MenuLine(
          key: Key('pick-line-$value'),
          icon: on ? Icons.check : null,
          word: word,
          onTap: () => Navigator.of(context).pop(value),
        ),
    ],
  ),
);
