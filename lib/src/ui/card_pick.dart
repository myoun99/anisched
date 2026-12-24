import 'package:flutter/material.dart';

import '../models/progress.dart';
import 'app_window.dart';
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
            for (final g in cards) _CardRow(group: g, now: now),
          ],
      ],
    ),
  );
}

class _CardRow extends StatelessWidget {
  const _CardRow({required this.group, required this.now});

  final PartGroup group;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final g = group;
    return InkWell(
      key: Key('pick-card-${g.key}'),
      onTap: () => Navigator.of(context).pop(g),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
        child: Row(
          spacing: 12,
          children: [
            StageMark(g.stageName),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${g.workTitle} ${g.episodeNumber}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    [
                      stageText(g.stageName),
                      if (g.partLabel != null) groupTitle(g),
                      cutsLeftLabel(g),
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: c.muted),
                  ),
                ],
              ),
            ),
            DueText(g.dueAt, g.status, now),
          ],
        ),
      ),
    );
  }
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
