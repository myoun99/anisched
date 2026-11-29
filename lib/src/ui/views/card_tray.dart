// The work tab's card tray: open units as chips, dragged onto a lane's
// day to give them a stretch of work there (유저 2026-11-29).
import 'package:flutter/material.dart';

import '../../models/progress.dart';
import '../client_chip.dart';
import '../format.dart';
import '../instant.dart';
import '../palette.dart';
import '../sliding_row.dart';
import '../part_line.dart';
import '../theme.dart';
import '../widgets.dart';

/// What a tray chip carries while dragged: its unit.
class TrayCard {
  const TrayCard(this.group);

  final PartGroup group;
}

/// The cuts of [g] still to do (in hand or on hold).
int cutsLeft(PartGroup g) => g.inHand + g.waiting;

/// The units the tray offers: the open ones, those with no estimate yet
/// first, then by deadline.
List<PartGroup> trayCards(Iterable<PartGroup> groups) {
  final open = [
    for (final g in groups)
      if (!g.archived && cutsLeft(g) > 0) g,
  ];
  int rank(PartGroup g) => estimateSpans(g).isEmpty ? 0 : 1;
  final far = DateTime(9999);
  open.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    if (r != 0) return r;
    return (a.dueAt ?? far).compareTo(b.dueAt ?? far);
  });
  return open;
}

/// Days a stretch dropped for [g] runs: its cuts left at its stage's
/// usual pace ([perDay] cuts a day), rounded, at least one.
int dropDays(PartGroup g, double? perDay) {
  final left = cutsLeft(g);
  if (perDay == null || perDay <= 0) return 1;
  final n = (left / perDay).round();
  return n < 1 ? 1 : n;
}

/// The tray: a search field, then the units as chips in a row that slides
/// sideways; a chip dragged up or down leaves the tray for the board.
class CardTray extends StatefulWidget {
  const CardTray({super.key, required this.groups, this.clientOf});

  final List<PartGroup> groups;
  final ClientTag? Function(PartGroup group)? clientOf;

  @override
  State<CardTray> createState() => _CardTrayState();
}

class _CardTrayState extends State<CardTray> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(PartGroup g, String q) {
    if (q.isEmpty) return true;
    final client = widget.clientOf?.call(g)?.name ?? '';
    final text = [
      g.workTitle,
      g.episodeNumber,
      stageText(g.stageName),
      client,
    ].join(' ').toLowerCase();
    return text.contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final q = _search.text.trim().toLowerCase();
    final cards = [
      for (final g in trayCards(widget.groups))
        if (_matches(g, q)) g,
    ];
    return DecoratedBox(
      key: const Key('card-tray'),
      decoration: BoxDecoration(
        color: c.panelAlt,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            const SizedBox(width: 8),
            SizedBox(
              width: 120,
              child: TextField(
                key: const Key('tray-search'),
                controller: _search,
                onTapOutside: unfocusOutside,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  isDense: true,
                  prefixIcon: Icon(Icons.search, size: 16, color: c.muted),
                  prefixIconConstraints: const BoxConstraints(minWidth: 26),
                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: SlidingRow(
                  key: const Key('tray-cards'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final g in cards)
                      _TrayChip(group: g, client: widget.clientOf?.call(g)),
                    const SizedBox(width: 2),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One unit in the tray: its client's colour, 「작품 화 공정」, cuts left.
/// Dragged up or down (sideways slides the tray), it is carried by the
/// pointer to a lane's day.
class _TrayChip extends StatelessWidget {
  const _TrayChip({required this.group, this.client});

  final PartGroup group;
  final ClientTag? client;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final g = group;
    final chip = DecoratedBox(
      decoration: BoxDecoration(
        color: c.panel,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Dot(client?.color ?? stageColor(g.stageName)),
            Text(
              '${g.workTitle} ${g.episodeNumber} ${stageText(g.stageName)}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            Text(
              '${cutsLeft(g)} cut',
              style: TextStyle(fontSize: 11, color: c.muted),
            ),
          ],
        ),
      ),
    );
    return Draggable<TrayCard>(
      key: Key('tray-chip-${g.key}'),
      data: TrayCard(g),
      affinity: Axis.vertical,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: Colors.transparent,
        child: FractionalTranslation(
          translation: const Offset(-0.5, -2.2),
          child: Opacity(opacity: 0.9, child: chip),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: chip),
      child: chip,
    );
  }
}
