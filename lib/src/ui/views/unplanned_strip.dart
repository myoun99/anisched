import 'package:flutter/material.dart';

import '../../models/progress.dart';
import '../format.dart';
import '../palette.dart';
import '../sliding_row.dart';
import '../text/strings.dart';
import '../theme.dart';
import '../widgets.dart';

/// What a strip's chip carries while dragged: its unit.
class UnplannedCard {
  const UnplannedCard(this.group);

  final PartGroup group;
}

/// The work chart's foot (docs/redesign 「아직 예정에 없는 작업」): the units
/// with work left and no plan, soonest deadline first, as chips in their
/// stage's colour. A press puts one where its deadline and the lanes have
/// room ([onPlace]), the chip before them all of them ([onPlaceAll]);
/// dragged up, it goes to the lane and day it is let go
/// over. It stands on the floor and never scrolls with the chart; with
/// nothing to offer it is not there.
class UnplannedStrip extends StatelessWidget {
  const UnplannedStrip({
    super.key,
    required this.groups,
    required this.now,
    required this.onPlace,
    required this.onPlaceAll,
    this.onUnfold,
  });

  final List<PartGroup> groups;
  final DateTime now;

  final ValueChanged<PartGroup>? onPlace;
  final VoidCallback? onPlaceAll;

  /// Folded to its title (a card takes the room); a press unfolds it.
  final VoidCallback? onUnfold;

  @override
  Widget build(BuildContext context) {
    if (groups.isEmpty) return const SizedBox.shrink();
    final c = AppColors.of(context);
    final folded = onUnfold != null;
    final title = Text(
      S.unplannedN.f({'n': groups.length}),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: folded ? 13 : 12,
        height: 1.25,
        fontWeight: FontWeight.w700,
      ),
    );
    final chips = SizedBox(
      height: _Chip.height,
      child: SlidingRow(
        key: const Key('unplanned-cards'),
        spacing: 8,
        children: [
          if (groups.length > 1)
            if (onPlaceAll case final all?)
              ChoicePill(
                key: const Key('unplanned-all'),
                label: S.placeAll.t,
                icon: Icons.playlist_add_check,
                onTap: all,
              ),
          for (final g in groups) _Chip(group: g, now: now, onPlace: onPlace),
        ],
      ),
    );
    return DecoratedBox(
      key: const Key('unplanned'),
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: folded
          ? InkWell(
              key: const Key('unplanned-unfold'),
              onTap: onUnfold,
              child: SizedBox(
                height: 44,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Expanded(child: title),
                      Icon(Icons.expand_less, size: 20, color: c.muted),
                    ],
                  ),
                ),
              ),
            )
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              // One row, however many there are: the chart keeps its room.
              child: Row(
                spacing: 10,
                children: [
                  SizedBox(width: 92, child: title),
                  Expanded(child: chips),
                ],
              ),
            ),
    );
  }
}

/// One unit: its title and stage over its cuts left and days left.
class _Chip extends StatelessWidget {
  const _Chip({required this.group, required this.now, this.onPlace});

  static const height = 46.0;

  final PartGroup group;
  final DateTime now;
  final ValueChanged<PartGroup>? onPlace;

  @override
  Widget build(BuildContext context) {
    final g = group;
    final due = dueLabel(g.dueAt, now, g.status);
    final chip = Material(
      color: stageColor(g.stageName),
      // LO's own colour is nearly the panel's.
      shape: RoundedRectangleBorder(
        side: BorderSide(color: AppColors.of(context).line),
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPlace == null ? null : () => onPlace!(g),
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${g.workTitle} ${g.episodeNumber}',
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    color: barInk,
                  ),
                ),
                Text(
                  [
                    stageText(g.stageName),
                    if (g.partLabel != null) groupTitle(g),
                    cutsLeftLabel(g),
                    due.text,
                  ].join(' · '),
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 1.25,
                    color: barInk,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (onPlace == null) return chip;
    return Draggable<UnplannedCard>(
      key: Key('unplanned-${g.key}'),
      data: UnplannedCard(g),
      // Sideways slides the row.
      affinity: Axis.vertical,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: Colors.transparent,
        child: FractionalTranslation(
          translation: const Offset(-0.5, -1.4),
          child: Opacity(opacity: 0.9, child: chip),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: chip),
      child: chip,
    );
  }
}
