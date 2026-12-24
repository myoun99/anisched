import 'package:flutter/material.dart';

import '../models/progress.dart';
import 'client_chip.dart';
import 'fit_text.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

/// A card as one row of a list to press: its stage's colour, its title,
/// under it its stage and part (and what else is told [under] it), and at
/// the right what the list is about ([side]).
class CardRow extends StatelessWidget {
  const CardRow({
    super.key,
    required this.group,
    required this.side,
    required this.onTap,
    this.under,
    this.band,
    this.padding = const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
  });

  final PartGroup group;
  final Widget side;
  final VoidCallback? onTap;
  final String? under;

  /// Its client's colour, down the row's left edge.
  final Color? band;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final g = group;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: padding,
        child: ColorBand(
          color: band,
          radius: 0,
          child: Row(
            spacing: 10,
            children: [
              StageMark(g.stageName),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FitText(
                      '${g.workTitle} ${g.episodeNumber}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    FitText(
                      [
                        stageText(g.stageName),
                        if (g.partLabel != null) groupTitle(g),
                        ?under,
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.of(context).muted,
                      ),
                    ),
                  ],
                ),
              ),
              side,
            ],
          ),
        ),
      ),
    );
  }
}
