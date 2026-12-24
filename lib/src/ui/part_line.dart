/// Shared pieces for views that list part × stage groups: a header, a
/// one-line summary and the details that open under it.
library;

import 'package:flutter/material.dart';

import '../controllers/unit_bundles.dart';
import '../models/progress.dart';
import 'client_chip.dart';
import 'date_span.dart';
import 'due_button.dart';
import 'fit_text.dart';
import 'fold.dart';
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

_Cols _colsFor(double width) => width >= _narrowLine
    ? (
        progress: _progressW,
        bar: 40,
        perDay: _perDayW,
        client: _clientW,
        signal: _signalW,
      )
    : (progress: 64, bar: 22, perDay: 40, client: 58, signal: 60);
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
    this.onLongPress,
    this.onDue,
    this.client,
    this.alone = false,
  });

  /// A card's head, not a line among others: no client's column kept (its
  /// details name it), so the card's own name has the room.
  final bool alone;

  /// The work's client, shown as a chip just left of the deadline.
  final ClientTag? client;

  /// Sets the unit's deadline (tap on the D label); null keeps it fixed.
  final ValueChanged<DateTime>? onDue;

  /// The unit (for a bundle, its [UnitBundle.lead]: the D shown).
  final PartGroup group;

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

  /// Picks or drops the whole group.
  final VoidCallback? onLongPress;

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
        onLongPress: onLongPress,
        hoverColor: c.hover,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.line)),
          ),
          child: SizedBox(
            height: 52,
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
                    width: alone ? 0 : cols.client,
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
        Flexible(
          child: Text(
            b == null ? '${g.handed}/${g.total}' : '${b.handed}/${b.total}',
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: TextStyle(fontSize: 12, color: c.muted),
          ),
        ),
        if (_waiting(b) > 0)
          HoldMark(
            key: Key('hold-mark-${b?.key ?? g.key}'),
            count: _waiting(b),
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

/// What opens under a line: dates, plan, pace, time and the cuts.
class PartDetails extends StatelessWidget {
  const PartDetails({
    super.key,
    required this.group,
    this.pace,
    this.extra = const [],
    this.highlighted,
    this.onTask,
    this.plan,
    this.usual,
    this.isPicked,
    this.onDue,
    this.onTaskLongPress,
    this.onKickoff,
    this.spans = const [],
    this.onSpan,
    this.onAddSpan,
    this.onRemoveSpan,
    this.onHold,
    this.loadRevisions,
    this.onEditRevision,
    this.client,
    this.onAddCuts,
    this.onHandedIn,
  });

  /// Corrects when a cut's [take] was handed in (the folded 「완료일」
  /// list); null keeps the dates fixed.
  final void Function(TaskRow task, int take, DateTime day)? onHandedIn;

  /// Adds cuts to the unit (the 「+」 at the end of its cuts); null hides
  /// it.
  final VoidCallback? onAddCuts;

  /// Puts the whole unit on hold or takes it off; null hides the button.
  final VoidCallback? onHold;

  /// The deadline's rounds, for the folded 「마감 차수」 list; null hides it.
  final Future<List<DueRevision>> Function()? loadRevisions;

  /// Corrects one round of the deadline.
  final void Function(int revision, DateTime due)? onEditRevision;

  final PartGroup group;
  final Pace? pace;

  /// More label/value pairs after the standard ones.
  final List<(String, String)> extra;

  /// A task to mark (e.g. the one the timer runs on).
  final int? highlighted;

  /// Tapping a cut, when the view wants it (e.g. to start the timer).
  final ValueChanged<List<TaskRow>>? onTask;

  /// The plan signal; its reason shows as one line.
  final PlanSignal? plan;

  /// The stage's usual speeds (overall · recent).
  final StagePace? usual;

  /// Whether a cut is picked for an action (filled like the highlight).
  final bool Function(TaskRow task)? isPicked;

  /// Sets the unit's deadline (tap on the 마감 fact).
  final ValueChanged<DateTime>? onDue;

  /// Sets the production start (착수); null keeps it fixed.
  final ValueChanged<DateTime>? onKickoff;

  /// Sets the user's own work start and end.
  /// The user's own estimate: its stretches of work, each a pill of its
  /// own (start → end, ×), then a 「+」 for another.
  final List<PlanSpan> spans;

  /// One stretch's new dates (by its id); null keeps them fixed.
  final void Function(int span, DateTime start, DateTime end)? onSpan;

  /// A new stretch; null hides the 「+」.
  final void Function(DateTime start, DateTime end)? onAddSpan;

  /// Takes a stretch away (by its id); null hides the ×.
  final ValueChanged<int>? onRemoveSpan;

  /// Long press on a cut: picks it for the bar's actions.
  final ValueChanged<List<TaskRow>>? onTaskLongPress;

  /// The work's client, at the right end of the top row (views whose rows
  /// do not show it themselves).
  final ClientTag? client;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final g = group;
    final slack = g.slackDays;
    final perDay = pace?.perDay;
    // Each date is its own button, titled with what it picks.
    Widget date(
      String key,
      DateTime? d,
      ValueChanged<DateTime>? onPicked,
      String title, {
      DateTime? near,
      String empty = '—',
    }) => DueButton(
      key: Key('$key-${g.key}'),
      title: title,
      due: d,
      near: near,
      onPicked: onPicked,
      child: Text(
        d == null ? empty : formatDate(d),
        style: onPicked == null
            ? null
            : TextStyle(
                decoration: TextDecoration.underline,
                decorationColor: c.faint,
              ),
      ),
    );
    // The schedule (start → deadline, its round), then the user's own
    // estimate (start → end): one pill a row, the start on the left, their
    // heads one width so the pills line up.
    final heads = [S.plannedDates.t, S.myPlan.t];
    final headWidth = DateSpanPill.headWidth(context, heads);
    final dates = [
      DateSpanPill(
        key: Key('span-production-${g.key}'),
        label: heads[0],
        labelWidth: headWidth,
        start: date(
          'details-kickoff',
          g.kickoffAt,
          onKickoff,
          S.pickKickoff.t,
          near: g.dueAt,
        ),
        end: date(
          'details-due',
          g.dueAt,
          onDue,
          S.pickDue.t,
          near: g.kickoffAt,
        ),
        trailing: [RoundBadge(g.dueRevision)],
        length: spanLengthText(g.kickoffAt, g.dueAt),
      ),
      // The estimate's stretches, one pill a row, the head on the first;
      // a 「+」 after them adds another (its dates picked in turn).
      for (final (i, sp) in spans.indexed)
        DateSpanPill(
          key: Key(i == 0 ? 'span-work-${g.key}' : 'span-work-${g.key}-$i'),
          label: i == 0 ? heads[1] : '',
          labelWidth: headWidth,
          start: date(
            i == 0 ? 'details-plan-start' : 'details-plan-start-$i',
            sp.start,
            onSpan == null ? null : (d) => onSpan!(sp.id, d, sp.end),
            S.pickPlanStart.t,
            near: sp.end,
          ),
          end: date(
            i == 0 ? 'details-plan-end' : 'details-plan-end-$i',
            sp.end,
            onSpan == null ? null : (d) => onSpan!(sp.id, sp.start, d),
            S.pickPlanEnd.t,
            near: sp.start,
          ),
          length: spanLengthText(sp.start, sp.end),
          trailing: [
            if (onRemoveSpan != null)
              _SpanRemove(
                key: Key('span-remove-${g.key}-$i'),
                onTap: () => onRemoveSpan!(sp.id),
              ),
          ],
        ),
      if (onAddSpan != null || spans.isEmpty)
        Row(
          key: Key('span-work-add-row-${g.key}'),
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            SizedBox(
              width: headWidth,
              child: Text(
                spans.isEmpty ? heads[1] : '',
                maxLines: 1,
                softWrap: false,
                style: TextStyle(fontSize: 12, color: c.muted),
              ),
            ),
            if (onAddSpan case final add?)
              _SpanAdd(
                key: Key('span-add-${g.key}'),
                onPicked: add,
                near: spans.isEmpty ? null : spans.last.end,
              )
            else
              Text('—', style: TextStyle(color: c.faint)),
          ],
        ),
    ];
    final facts = <(String, String)>[
      (S.slack.t, slack == null ? '—' : S.days.f({'n': slack})),
      (S.perDay.t, perDay == null ? '—' : '${perDay.toStringAsFixed(1)} cut'),
      (S.time.t, formatWorked(g.worked)),
      if (usual != null)
        (
          S.usual.t,
          '${_perDay(usual!.overall)} · ${S.recent.t} ${_perDay(usual!.recent)}',
        ),
      if (plan case PlanNotStarted(:final startAt)) ('IN', formatDate(startAt)),
      ...extra,
    ];
    // The cuts handed in, a shared group once (its first cut speaks).
    final handed = [
      for (final u in cutUnits(g.tasks))
        if (u.first.handedIn.isNotEmpty) u,
    ];
    final reason = plan == null ? null : planReason(plan!);
    final reasonColor = plan == null
        ? null
        : switch (planTone(plan!)) {
            PlanTone.red => c.retake,
            PlanTone.amber => c.submitted,
            PlanTone.none => c.muted,
          };
    return DecoratedBox(
      key: Key('details-${g.key}'),
      decoration: BoxDecoration(
        color: c.panelAlt,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(lineInset, 10, 14, 12),
        child: DefaultTextStyle.merge(
          style: _tabular,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              _topRow(context),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: dates,
              ),
              Wrap(
                spacing: 20,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final (k, v) in facts)
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '$k  ',
                            style: TextStyle(fontSize: 12, color: c.muted),
                          ),
                          TextSpan(text: v),
                        ],
                      ),
                    ),
                ],
              ),
              if (loadRevisions != null && g.dueAt != null) ...[
                FoldToggle(
                  key: Key('fold-rounds-${g.key}'),
                  state: Folds.dueRounds,
                  label: S.dueRounds.t,
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: Folds.dueRounds,
                  builder: (context, open, _) => !open
                      ? const SizedBox.shrink()
                      : DueRevisionList(
                          load: loadRevisions!,
                          current: g.dueAt,
                          onEdit: onEditRevision,
                        ),
                ),
              ],
              if (handed.isNotEmpty) ...[
                FoldToggle(
                  key: Key('fold-handed-${g.key}'),
                  state: Folds.handedIn,
                  label: S.handedIn.t,
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: Folds.handedIn,
                  builder: (context, open, _) => !open
                      ? const SizedBox.shrink()
                      : _HandedInList(units: handed, onPicked: onHandedIn),
                ),
              ],
              if (reason != null)
                Row(
                  spacing: 8,
                  children: [
                    Dot(reasonColor!),
                    Flexible(
                      child: Text(
                        reason,
                        style: TextStyle(
                          color: reasonColor,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              // The cuts — or an item card's items (콘티, characters) —
              // each a chip, as the cuts are (유저 2026-11-29).
              ...[
                FoldToggle(
                  key: Key('fold-cuts-${g.key}'),
                  state: Folds.cutsInDetails,
                  label: groupCount(g),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: Folds.cutsInDetails,
                  builder: (context, open, _) => !open
                      ? const SizedBox.shrink()
                      : Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            // A shared group is one chip, picked whole.
                            for (final u in cutUnits(g.tasks))
                              _CutChip(
                                waiting:
                                    u.first.handedOff ||
                                    (u.first.waiting && u.first.status.isOpen),
                                unit: u,
                                onTap: onTask == null ? null : () => onTask!(u),
                                onLongPress: onTaskLongPress == null
                                    ? null
                                    : () => onTaskLongPress!(u),
                                picked: u.any(
                                  (t) =>
                                      t.id == highlighted ||
                                      (isPicked?.call(t) ?? false),
                                ),
                              ),
                            if (onAddCuts != null)
                              _AddCutChip(
                                key: Key('cut-add-${g.key}'),
                                // 「컷 추가」, 「콘티 추가」: one pattern.
                                tooltip: S.addX.f({
                                  'x': g.kind == GroupKind.items
                                      ? stageText(g.stageName)
                                      : S.cutNoun.t,
                                }),
                                onTap: onAddCuts!,
                              ),
                          ],
                        ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// When each cut was handed in: the cut, then each take's date (the
/// first plain, a retake's after its 「T2」), each date a button that
/// corrects it.
class _HandedInList extends StatelessWidget {
  const _HandedInList({required this.units, this.onPicked});

  final List<List<TaskRow>> units;
  final void Function(TaskRow task, int take, DateTime day)? onPicked;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Wrap(
      spacing: 18,
      runSpacing: 4,
      children: [
        for (final u in units)
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Text(unitText(u), style: TextStyle(fontSize: 12, color: c.muted)),
              for (final MapEntry(key: take, value: at)
                  in (u.first.handedIn.entries.toList()
                    ..sort((a, b) => a.key.compareTo(b.key))))
                DueButton(
                  key: Key('handed-${u.first.id}-$take'),
                  title: take == 1 ? S.handedIn.t : 'T$take · ${S.handedIn.t}',
                  due: at,
                  onPicked: onPicked == null
                      ? null
                      : (d) => onPicked!(u.first, take, d),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        if (take > 1)
                          TextSpan(
                            text: 'T$take ',
                            style: TextStyle(
                              fontSize: 11,
                              color: c.retake,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        TextSpan(
                          text: formatDate(at),
                          style: onPicked == null
                              ? null
                              : TextStyle(
                                  decoration: TextDecoration.underline,
                                  decorationColor: c.faint,
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// The 「+」 after a unit's cuts: adds cuts to it.
class _AddCutChip extends StatelessWidget {
  const _AddCutChip({super.key, required this.onTap, required this.tooltip});

  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: c.line),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Icon(Icons.add, size: 16, color: c.muted),
          ),
        ),
      ),
    );
  }
}

/// One cut in the opened details: its name in its status's colour, take,
/// length (when known) and own
/// deadline; faded when on hold or pulled.
class _CutChip extends StatelessWidget {
  const _CutChip({
    required this.unit,
    required this.picked,
    this.waiting = false,
    this.onTap,
    this.onLongPress,
  });

  /// The cut's tasks: one, or a shared group's (one chip).
  final List<TaskRow> unit;

  TaskRow get task => unit.first;

  /// Filled: picked for an action, or the one the timer runs on.
  final bool picked;
  final VoidCallback? onTap;

  /// Long press: picks the cut.
  final VoidCallback? onLongPress;

  /// On hold or pulled: drawn faint.
  final bool waiting;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = Theme.of(context).colorScheme.primary;
    final t = task;
    // A shared cut looks like any other: only its words differ.
    final Widget face = CutBlock(
      picked: picked,
      children: [
        if (t.archived)
          Icon(Icons.archive_outlined, size: 12, color: c.muted)
        else if (t.handedOff)
          Icon(Icons.person_remove_outlined, size: 12, color: c.muted)
        else if (t.waiting && t.status.isOpen)
          const HoldMark(),
        Flexible(
          child: FitText.rich(
            tooltip: false,
            TextSpan(
              children: [
                TextSpan(
                  text: unitText(unit),
                  // The number in its status's colour (no dot).
                  style: TextStyle(
                    color: c.ink(t.status),
                    fontWeight: FontWeight.w700,
                    decoration: t.handedOff ? TextDecoration.lineThrough : null,
                  ),
                ),
                if (unit.length == 1 && t.sharedLabel != null)
                  TextSpan(
                    text: ' ${t.sharedLabel}',
                    style: TextStyle(fontSize: 10, color: c.muted),
                  ),
                if (t.take > 1)
                  TextSpan(
                    text: ' T${t.take}',
                    style: TextStyle(
                      color: c.retake,
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                    ),
                  ),
                // No length: nothing (not a dash).
                if (t.lengthMs != null)
                  TextSpan(
                    text: '  ${formatLength(t.lengthMs)}',
                    style: TextStyle(color: c.muted),
                  ),
                if (t.dueOverridden)
                  TextSpan(
                    text: '  ${formatDate(t.dueAt)}',
                    style: TextStyle(
                      color: accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    final child = waiting ? Opacity(opacity: 0.45, child: face) : face;
    if (onTap == null && onLongPress == null) return child;
    return InkWell(
      key: Key('cut-${task.id}'),
      borderRadius: BorderRadius.circular(5),
      onTap: onTap,
      onLongPress: onLongPress,
      child: child,
    );
  }
}

extension on PartDetails {
  /// 「보유 n · 대기 m」, the hold's reason and expected day, and the
  /// hold button.
  /// From the left: the unit's status, the cuts in hand (and on hold, with
  /// why and until when), all its cuts; the hold button, then its client
  /// at the right end.
  Widget _topRow(BuildContext context) {
    final c = AppColors.of(context);
    final g = group;
    final waitingTask = g.tasks.where((t) => t.waiting && t.status.isOpen);
    final note = waitingTask.isEmpty ? null : waitingTask.first;
    final allWaiting = g.inHand == 0 && g.waiting > 0;
    return Row(
      spacing: 10,
      children: [
        Expanded(
          flex: 2,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: g.status.label,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: c.ink(g.status),
                  ),
                ),
                TextSpan(
                  text: '  ·  ${S.inHand.f({'n': g.inHand})}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (g.waiting > 0)
                  TextSpan(
                    text: '  ·  ${S.onHold.f({'n': g.waiting})}',
                    style: TextStyle(color: c.submitted),
                  ),
                if (note?.waitReason case final r?)
                  TextSpan(
                    text: '  $r',
                    style: TextStyle(color: c.muted),
                  ),
                if (note?.waitUntil case final u?)
                  TextSpan(
                    text: '  → ${formatDate(u)}',
                    style: TextStyle(color: c.muted),
                  ),
                TextSpan(
                  text: '  ·  ${g.total} cut',
                  style: TextStyle(color: c.muted),
                ),
              ],
            ),
            key: Key('holding-${g.key}'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
        ),
        if (onHold != null && g.tasks.any((t) => t.status.isOpen))
          TextButton.icon(
            key: Key('hold-${g.key}'),
            onPressed: onHold,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            icon: Icon(
              allWaiting
                  ? Icons.play_circle_outline
                  : Icons.pause_circle_outline,
              size: 16,
            ),
            label: Text(allWaiting ? S.unhold.t : S.hold.t),
          ),
        if (client case final tag?)
          Flexible(
            child: ColorChip.of(tag, key: Key('details-client-${g.key}')),
          ),
      ],
    );
  }
}

String _perDay(UsualPace p) {
  final d = p.perDay;
  return d == null ? '—' : '${d.toStringAsFixed(1)} cut';
}

/// Everything a unit's opened details need from the app — one bundle the
/// shell makes once and every view that opens a unit (list, timeline)
/// uses, so the details are the same widget wired the same way.
class UnitWiring {
  const UnitWiring({
    this.signals = const {},
    this.paces = const {},
    this.selection,
    this.clientOf,
    this.onTaskTap,
    this.onDue,
    this.onKickoff,
    this.onSpan,
    this.onAddSpan,
    this.onRemoveSpan,
    this.onHold,
    this.revisionsOf,
    this.onEditRevision,
    this.onAddCuts,
    this.onHandedIn,
  });

  /// Corrects when a cut's take was handed in.
  final void Function(TaskRow task, int take, DateTime day)? onHandedIn;

  /// Adds cuts to a unit (not a storyboard).
  final void Function(PartGroup group)? onAddCuts;

  /// Deadline and plan signals by group key (reader.signals).
  final Map<String, GroupSignals> signals;

  /// Usual speeds by stage name (reader.stagePaces).
  final Map<String, StagePace> paces;

  /// Tasks picked for an action, shared by every view.
  final TaskSelection? selection;

  /// A unit's client (its work's), for the list's chip and the details.
  final ClientTag? Function(PartGroup group)? clientOf;

  /// A cut tapped in the details (starts the timer, or picks it while
  /// picking); null: taps pick.
  final ValueChanged<List<TaskRow>>? onTaskTap;

  final void Function(PartGroup group, DateTime due)? onDue;
  final void Function(PartGroup group, DateTime kickoff)? onKickoff;

  /// The estimate's stretches: one's new dates, a new one for a unit,
  /// one taken away (by id).
  final void Function(int span, DateTime start, DateTime end)? onSpan;
  final void Function(PartGroup group, DateTime start, DateTime end)? onAddSpan;
  final ValueChanged<int>? onRemoveSpan;
  final void Function(PartGroup group)? onHold;
  final Future<List<DueRevision>> Function(PartGroup group)? revisionsOf;
  final void Function(PartGroup group, int revision, DateTime due)?
  onEditRevision;

  /// The details of [p], opened under its line or row; [client] adds its
  /// client (where the row itself does not show it).
  Widget details(PartGroup p, {bool client = false}) {
    final sel = selection;
    return PartDetails(
      group: p,
      client: client ? clientOf?.call(p) : null,
      pace: signals[p.key]?.pace,
      plan: signals[p.key]?.plan,
      usual: paces[p.stageName],
      isPicked: sel?.has,
      onTask: onTaskTap ?? sel?.toggleUnit,
      onDue: onDue == null ? null : (d) => onDue!(p, d),
      onTaskLongPress: sel?.toggleUnit,
      onKickoff: onKickoff == null ? null : (d) => onKickoff!(p, d),
      spans: p.planSpans,
      onSpan: onSpan,
      onAddSpan: onAddSpan == null ? null : (a, b) => onAddSpan!(p, a, b),
      onRemoveSpan: onRemoveSpan,
      onHold: onHold == null ? null : () => onHold!(p),
      loadRevisions: revisionsOf == null || p.kind == GroupKind.noPart
          ? null
          : () => revisionsOf!(p),
      onEditRevision: onEditRevision == null
          ? null
          : (n, d) => onEditRevision!(p, n, d),
      onAddCuts: onAddCuts == null ? null : () => onAddCuts!(p),
      onHandedIn: onHandedIn,
    );
  }
}

/// A stretch's ×: takes it away.
class _SpanRemove extends StatelessWidget {
  const _SpanRemove({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: S.remove.t,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Icon(Icons.close, size: 14, color: AppColors.of(context).muted),
    ),
  );
}

/// The estimate's 「+」: a new stretch, its start then its end picked in
/// turn (the start opens on [near], the last stretch's end, else today;
/// the end on the start).
class _SpanAdd extends StatelessWidget {
  const _SpanAdd({super.key, required this.onPicked, this.near});

  final void Function(DateTime start, DateTime end) onPicked;
  final DateTime? near;

  Future<void> _add(BuildContext context) async {
    final a = await pickDay(context, title: S.pickPlanStart.t, near: near);
    if (a == null || !context.mounted) return;
    final b = await pickDay(context, title: S.pickPlanEnd.t, near: a);
    if (b == null) return;
    onPicked(a, b.isBefore(a) ? a : b);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Tooltip(
      message: S.addSpan.t,
      child: InkWell(
        onTap: () => _add(context),
        borderRadius: BorderRadius.circular(999),
        child: PillBox(child: Icon(Icons.add, size: 16, color: c.muted)),
      ),
    );
  }
}
