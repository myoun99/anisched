/// Shared pieces for views that list part × stage groups: a header, a
/// one-line summary and the details that open under it.
library;

import 'package:flutter/material.dart';

import '../controllers/unit_bundles.dart';
import '../models/progress.dart';
import 'client_chip.dart';
import 'due_button.dart';
import 'fit_text.dart';
import 'hold.dart';
import 'format.dart';
import 'palette.dart';
import '../controllers/selection.dart';
import 'theme.dart';
import 'widgets.dart';
import 'text/strings.dart';

/// The left inset of a line's text and its opened details.
const lineInset = 14.0;
const _progressW = 112.0;
const _signalW = 100.0;

/// What today asks of a unit (「3/day」).
const _perDayW = 64.0;

/// The client column: its chip.
const _clientW = 104.0;

/// Lines narrower than this squeeze their columns (every column stays, on
/// every screen: 유저 2026-11-29, 「폰이라고 다르게 하지 않음」).
const _narrowLine = 560.0;

/// A line's column widths: full, or squeezed under [_narrowLine].
typedef _Cols = ({
  double progress,
  double bar,
  double perDay,
  double client,
  double signal,
});

_Cols _colsFor(double width) {
  if (width >= _narrowLine) {
    return (
      progress: _progressW,
      bar: 40,
      perDay: _perDayW,
      client: _clientW,
      signal: _signalW,
    );
  }
  // Narrower still (a card open beside the list), all give way alike, so
  // the names keep their share.
  final by = (width / 390).clamp(0.5, 1.0);
  return (
    progress: 64 * by,
    bar: 22 * by,
    perDay: 40 * by,
    client: 58 * by,
    signal: 60 * by,
  );
}

const _tabular = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

class PartHeader extends StatelessWidget {
  const PartHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final style = TextStyle(fontSize: 12, color: c.muted);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.panelAlt,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: SizedBox(
        height: 30,
        child: LayoutBuilder(
          builder: (context, box) {
            final cols = _colsFor(box.maxWidth);
            return Row(
              children: [
                const SizedBox(width: lineInset),
                Expanded(child: FitText(S.title.t, style: style)),
                SizedBox(
                  width: cols.progress,
                  child: FitText(S.progress.t, style: style),
                ),
                SizedBox(
                  width: cols.perDay,
                  child: FitText(
                    S.perDay.t,
                    style: style,
                    textAlign: TextAlign.right,
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: cols.client,
                  child: FitText(S.client.t, style: style),
                ),
                SizedBox(
                  width: cols.signal,
                  child: FitText(
                    S.due.t,
                    style: style,
                    textAlign: TextAlign.right,
                  ),
                ),
                const SizedBox(width: 14),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Name, progress and the date signal for one group. Tapping opens it.
class PartLine extends StatelessWidget {
  const PartLine({
    super.key,
    required this.group,
    this.bundle,
    required this.now,
    required this.dayStartMinutes,
    required this.expanded,
    required this.selected,
    required this.onTap,
    this.dimmed = false,
    this.signal,
    this.signals,
    this.picked = Picked.none,
    this.onDue,
    this.client,
  });

  /// The work's client, shown as a chip just left of the deadline.
  final ClientTag? client;

  /// Sets the unit's deadline (tap on the D label); null keeps it fixed.
  final ValueChanged<DateTime>? onDue;

  /// The unit (for a bundle, its [UnitBundle.lead]: the D shown).
  final PartGroup group;

  /// A line's height, whatever it shows.
  static const height = 52.0;

  /// Several stages of the same cuts on one line (「LO・原画」); null or
  /// single for a plain unit's line.
  final UnitBundle? bundle;
  final DateTime now;
  final int dayStartMinutes;
  final bool expanded;
  final bool selected;
  final VoidCallback onTap;

  /// Fades the line (work whose planned start is still ahead).
  final bool dimmed;

  /// Replaces the deadline label, e.g. one built from precomputed days.
  final Widget? signal;

  /// The group's deadline and plan signals; when given they fill the D
  /// slot and a plan that has not started dims the line.
  final GroupSignals? signals;

  /// How much of the group is picked for an action (fill colour only).
  final Picked picked;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final g = group;
    final b = bundle == null || bundle!.single ? null : bundle;
    final fill = switch (picked) {
      Picked.all => c.selected,
      Picked.some => Color.lerp(c.panel, c.selected, 0.5)!,
      // An opened line shares its details' shade: no caret needed to
      // tell it is open (a tap opens and closes it).
      Picked.none => expanded ? c.panelAlt : (selected ? c.hover : c.panel),
    };
    Widget lineOf(_Cols cols) => Material(
      color: fill,
      child: InkWell(
        key: Key('line-${b?.key ?? g.key}'),
        onTap: onTap,
        hoverColor: c.hover,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.line)),
          ),
          child: SizedBox(
            height: height,
            child: DefaultTextStyle.merge(
              style: _tabular,
              child: Row(
                children: [
                  // The work's band is the line's left edge (유저
                  // 2026-12-01: nothing before it); the name starts
                  // where the line's inset puts it, band or none.
                  Expanded(child: _title(c, b)),
                  SizedBox(
                    width: cols.progress,
                    child: _progressCell(c, b, cols.bar),
                  ),
                  SizedBox(
                    key: Key('per-day-${b?.key ?? g.key}'),
                    width: cols.perDay,
                    child: FitText(
                      perDayText(signals?.pace),
                      textAlign: TextAlign.right,
                      style: TextStyle(color: c.muted),
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: cols.client,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: client == null
                          ? null
                          : ColorChip.of(
                              client!,
                              key: Key('client-${b?.key ?? g.key}'),
                            ),
                    ),
                  ),
                  // Only the D label opens the date picker; the rest of the
                  // slot belongs to the line (open / pick).
                  SizedBox(
                    width: cols.signal,
                    height: 40,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: _due(),
                    ),
                  ),
                  const SizedBox(width: 14),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final line = LayoutBuilder(
      builder: (context, box) => lineOf(_colsFor(box.maxWidth)),
    );
    final fade =
        dimmed ||
        g.faded ||
        (signals?.plan is PlanNotStarted &&
            planTone(signals!.plan) == PlanTone.none);
    return fade ? Opacity(opacity: 0.5, child: line) : line;
  }

  /// Work and episode with the stage (a bundle's stages, the one whose D
  /// shows darker); under them, the part and cut range.
  Widget _title(AppColors c, UnitBundle? b) {
    final g = group;
    // A work with a colour wears it as a band at the line's left edge
    // (유저 2026-11-30); one without has none — the name keeps the line's
    // inset either way, so the names line up down the list.
    return ColorBand(
      color: ownColor(g.workColor),
      radius: 0,
      gap: lineInset - ColorBand.width,
      child: _titleWords(c, b),
    );
  }

  Widget _titleWords(AppColors c, UnitBundle? b) {
    final g = group;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        // The line's long press picks it: no tooltips here; the opened
        // details show every word.
        FitText.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '${g.workTitle} ${g.episodeNumber}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (b == null)
                TextSpan(
                  text: '  ${stageText(g.stageName)}',
                  style: TextStyle(color: c.muted),
                )
              else ...[
                const TextSpan(text: '  '),
                for (final (i, s) in b.stages.indexed)
                  TextSpan(
                    text: '${i == 0 ? '' : '・'}${stageText(s.stageName)}',
                    style: TextStyle(color: s == g ? null : c.muted),
                  ),
              ],
            ],
          ),
          tooltip: false,
        ),
        if (partCutsLine(g).isNotEmpty)
          FitText(
            partCutsLine(g),
            style: TextStyle(fontSize: 12, color: c.muted),
            tooltip: false,
          ),
      ],
    );
  }

  /// The progress bar(s), handed / all, and the hold mark.
  Widget _progressCell(AppColors c, UnitBundle? b, double bar) {
    final g = group;
    return Row(
      spacing: 5,
      children: [
        SizedBox(width: bar, child: _progress(b)),
        // Squeezed together when the card takes most of the width.
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 5,
              children: [
                Text(
                  b == null
                      ? '${g.handed}/${g.total}'
                      : '${b.handed}/${b.total}',
                  style: TextStyle(fontSize: 12, color: c.muted),
                ),
                if (_waiting(b) > 0)
                  HoldMark(
                    key: Key('hold-mark-${b?.key ?? g.key}'),
                    count: _waiting(b),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// The D label (or the given signal), a button for the deadline.
  Widget _due() {
    final g = group;
    return DueButton(
      key: Key('due-${g.key}'),
      title: S.pickDue.t,
      due: g.dueAt,
      near: g.kickoffAt,
      onPicked: onDue,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child:
                    signal ??
                    (signals == null
                        ? null
                        : SignalLabel(
                            due: signals!.due,
                            plan: signals!.plan,
                          )) ??
                    DueText(
                      g.dueAt,
                      g.status,
                      now,
                      dayStartMinutes: dayStartMinutes,
                    ),
              ),
            ),
            RoundBadge(g.dueRevision),
          ],
        ),
      ),
    );
  }

  int _waiting(UnitBundle? b) =>
      b == null ? group.waiting : b.stages.fold(0, (n, s) => n + s.waiting);

  Widget _progress(UnitBundle? b) {
    if (b == null) return PartProgress(group, height: 4);
    // One thin bar per stage, stacked.
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [for (final s in b.stages) PartProgress(s, height: 3)],
    );
  }
}

/// What today asks of a unit, as a short token: 「3/day」, 「2.5/day」;
/// nothing without a pace or with nothing left.
String perDayText(Pace? pace) {
  if (pace == null || pace.remaining == 0) return '';
  final n = pace.today;
  final shown = n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(1);
  return '$shown/day';
}

/// What the list and the charts draw cards with, from the shell.
class UnitWiring {
  const UnitWiring({
    this.signals = const {},
    this.paces = const {},
    this.selection,
    this.clientOf,
    this.onDue,
  });

  /// Deadline and plan signals by group key (reader.signals).
  final Map<String, GroupSignals> signals;

  /// Usual speeds by stage name (reader.stagePaces).
  final Map<String, StagePace> paces;

  /// Tasks picked for an action, shared by every view.
  final TaskSelection? selection;

  /// A unit's client (its work's).
  final ClientTag? Function(PartGroup group)? clientOf;

  /// A deadline picked on a line's D label.
  final void Function(PartGroup group, DateTime due)? onDue;
}
