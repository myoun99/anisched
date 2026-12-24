import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/timer_cut.dart';
import '../models/catalogue.dart';
import '../models/progress.dart';
import 'client_chip.dart';
import 'cut_window.dart';
import 'date_span.dart';
import 'due_button.dart';
import 'fit_text.dart';
import 'fold.dart';
import 'format.dart';
import 'hold.dart';
import 'app_window.dart';
import 'plan_actions.dart';
import 'text/strings.dart';
import 'theme.dart';
import 'widgets.dart';

/// The open card (docs/redesign 「카드와 컷 창」): one widget in one place
/// for every screen — under it standing, [beside] it lying. Its name and
/// days left stay; under them, scrolling: start and finish, the cuts, what
/// a day asks, the production's dates and the user's own plan, and the
/// rest folded in 「더 보기」.
class WorkCard extends StatelessWidget {
  const WorkCard({
    super.key,
    required this.group,
    required this.cut,
    required this.act,
    required this.now,
    required this.beside,
    required this.onClose,
  });

  final PartGroup group;
  final TimerCut cut;
  final PlanActions act;
  final DateTime now;

  /// Beside the screen (its line on the left), else under it.
  final bool beside;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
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
          _head(context),
          Expanded(
            child: OwnScroll(
              // Another card starts at its top.
              key: ValueKey('card-body-${group.key}'),
              builder: (controller) => SingleChildScrollView(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
                child: _body(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _head(BuildContext context) {
    final c = AppColors.of(context);
    final g = group;
    final due = dueLabel(g.dueAt, now, g.status);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 4),
      child: Row(
        children: [
          StageMark(g.stageName),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FitText(
                  '${g.workTitle} ${g.episodeNumber}',
                  key: const Key('card-name'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                FitText(
                  [
                    stageText(g.stageName),
                    if (partCutsLine(g).isNotEmpty) partCutsLine(g),
                  ].join(' · '),
                  style: TextStyle(fontSize: 12, color: c.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          DueButton(
            key: const Key('card-due'),
            title: S.pickDue.t,
            due: g.dueAt,
            near: g.kickoffAt,
            onPicked: act.when((d) => act.setDue(g, d)),
            child: Row(
              children: [
                Text(
                  due.text,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: due.tone == DueTone.late
                        ? Theme.of(context).colorScheme.error
                        : null,
                  ),
                ),
                RoundBadge(g.dueRevision),
              ],
            ),
          ),
          IconButton(
            key: const Key('card-close'),
            tooltip: S.close.t,
            onPressed: onClose,
            icon: const Icon(Icons.close, size: 22),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    final g = group;
    final signals = act.data.signals[g.key];
    // Past due, its red days say it all: how full a day would be is no
    // longer the news.
    final late = dueLabel(g.dueAt, now, g.status).tone == DueTone.late;
    final reason = switch (signals?.plan) {
      final p? when !late => planReason(p),
      _ => null,
    };
    return Column(
      key: Key('details-${g.key}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _buttons(),
        _cuts(context),
        _ask(context, signals?.pace?.perDay),
        if (reason != null)
          Row(
            spacing: 8,
            children: [
              Dot(planColor(context, signals!.plan)),
              Expanded(
                child: Text(
                  reason,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: planColor(context, signals.plan),
                  ),
                ),
              ),
            ],
          ),
        _dates(context),
        Align(
          alignment: Alignment.centerLeft,
          child: FoldToggle(
            key: const Key('card-more'),
            state: Folds.cardMore,
            label: S.more.t,
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: Folds.cardMore,
          builder: (context, open, _) =>
              open ? _more(context) : const SizedBox.shrink(),
        ),
      ],
    );
  }

  /// Start (the timer, on this card's cut or its next one) and finish.
  Widget _buttons() {
    final g = group;
    final runs = cut.runsOn(g.tasks);
    final done = g.status == TaskStatus.submitted;
    // The timer's own cut when it is this card's, else the next in hand.
    final on = g.tasks.where((t) => t.id == cut.taskId && t.isOpen).firstOrNull;
    final next = on ?? g.tasks.where((t) => t.inHand).firstOrNull;
    return Row(
      spacing: 8,
      children: [
        Expanded(
          child: WideButton(
            key: const Key('card-start'),
            main: true,
            icon: runs ? Icons.pause_rounded : Icons.play_arrow_rounded,
            word: runs ? S.timerPause.t : S.startWork.t,
            onTap: runs
                ? cut.toggle
                : next == null || cut.timer == null
                ? null
                : () => cut.start(next.id),
          ),
        ),
        Expanded(
          child: WideButton(
            key: const Key('card-finish'),
            icon: done ? Icons.undo : Icons.check_circle_outline,
            word: done ? S.undoDone.t : S.finishAll.t,
            onTap: act.when(() => act.finish(g.tasks, say: true)),
          ),
        ),
      ],
    );
  }

  /// The cuts — or an item card's items — each a chip: its circle done or
  /// not, its number the cut's own window. Picking, both pick it.
  Widget _cuts(BuildContext context) {
    final g = group;
    final sel = act.data.selection;
    return ListenableBuilder(
      listenable: sel,
      builder: (context, _) => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          // A shared group is one chip.
          for (final u in cutUnits(g.tasks))
            _CutChip(
              unit: u,
              lit: u.any((t) => sel.has(t) || t.id == cut.taskId),
              onDone: sel.picking
                  ? () => sel.toggleUnit(u)
                  : act.when(() => act.finish(u, say: true)),
              onName: () => sel.picking
                  ? sel.toggleUnit(u)
                  : unawaited(showCutWindow(context, u, cut: cut, act: act)),
            ),
          if (act.data.writable)
            _AddCutChip(
              key: Key('cut-add-${g.key}'),
              // 「컷 추가」, 「콘티 추가」: one pattern.
              tooltip: S.addX.f({
                'x': g.kind == GroupKind.items
                    ? stageText(g.stageName)
                    : S.cutNoun.t,
              }),
              onTap: () => unawaited(act.addCuts(g)),
            ),
        ],
      ),
    );
  }

  /// What is left and what a day asks; on hold, why and until when; its
  /// client at the right.
  Widget _ask(BuildContext context, double? perDay) {
    final c = AppColors.of(context);
    final g = group;
    final held = g.tasks.where((t) => t.waiting && t.isOpen).firstOrNull;
    return Row(
      spacing: 10,
      children: [
        Expanded(
          child: Text.rich(
            key: Key('holding-${g.key}'),
            TextSpan(
              children: [
                TextSpan(
                  text: g.toSubmit == 0
                      ? S.allFinished.t
                      : [
                          S.leftN.f({'n': cutsLeftLabel(g)}),
                          if (perDay != null)
                            S.perDayN.f({
                              'n': '${perDay.toStringAsFixed(1)} cut',
                            }),
                        ].join(' · '),
                ),
                if (g.waiting > 0)
                  TextSpan(
                    text: '  ${S.onHold.f({'n': g.waiting})}',
                    style: TextStyle(color: c.submitted),
                  ),
                if (held?.waitReason case final r?)
                  TextSpan(
                    text: '  $r',
                    style: TextStyle(color: c.muted),
                  ),
                if (held?.waitUntil case final u?)
                  TextSpan(
                    text: '  → ${formatDate(u)}',
                    style: TextStyle(color: c.muted),
                  ),
              ],
            ),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ),
        if (act.clientOf(g) case final tag?)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 140),
            child: ColorChip.of(tag, key: Key('details-client-${g.key}')),
          ),
      ],
    );
  }

  /// The production's dates (its round), then the user's own plan: one
  /// pill a row, their heads one width so the pills line up.
  Widget _dates(BuildContext context) {
    final c = AppColors.of(context);
    final g = group;
    final spans = g.planSpans;
    final heads = [S.plannedDates.t, S.myPlan.t];
    final headWidth = DateSpanPill.headWidth(context, heads);
    Widget date(
      String key,
      DateTime? d,
      ValueChanged<DateTime>? onPicked,
      String title, {
      DateTime? near,
      DateTime? last,
    }) => DueButton(
      last: last,
      key: Key('$key-${g.key}'),
      title: title,
      due: d,
      near: near,
      onPicked: onPicked,
      child: Text(
        d == null ? '—' : formatDate(d),
        style: onPicked == null
            ? null
            : TextStyle(
                decoration: TextDecoration.underline,
                decorationColor: c.faint,
              ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 7,
      children: [
        DateSpanPill(
          key: Key('span-production-${g.key}'),
          label: heads[0],
          labelWidth: headWidth,
          start: date(
            'details-kickoff',
            g.kickoffAt,
            act.when((d) => act.setKickoff(g, d)),
            S.pickKickoff.t,
            near: g.dueAt,
            last: g.dueAt,
          ),
          end: date(
            'details-due',
            g.dueAt,
            act.when((d) => act.setDue(g, d)),
            S.pickDue.t,
            near: g.kickoffAt,
          ),
          trailing: [RoundBadge(g.dueRevision)],
          length: spanLengthText(g.kickoffAt, g.dueAt),
        ),
        for (final (i, sp) in spans.indexed)
          DateSpanPill(
            key: Key(i == 0 ? 'span-work-${g.key}' : 'span-work-${g.key}-$i'),
            label: i == 0 ? heads[1] : '',
            labelWidth: headWidth,
            start: date(
              i == 0 ? 'details-plan-start' : 'details-plan-start-$i',
              sp.start,
              act.when((d) => act.moveSpan(sp.id, d, sp.end)),
              S.pickPlanStart.t,
              near: sp.end,
            ),
            end: date(
              i == 0 ? 'details-plan-end' : 'details-plan-end-$i',
              sp.end,
              act.when((d) => act.moveSpan(sp.id, sp.start, d)),
              S.pickPlanEnd.t,
              near: sp.start,
            ),
            length: spanLengthText(sp.start, sp.end),
            trailing: [
              if (act.data.writable)
                _SpanRemove(
                  key: Key('span-remove-${g.key}-$i'),
                  onTap: () => act.removeSpan(sp.id),
                ),
            ],
          ),
        Row(
          key: Key('span-work-add-row-${g.key}'),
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
            if (act.data.writable && g.unplanned)
              Flexible(
                child: ChoicePill(
                  key: const Key('card-fit'),
                  label: S.fitToDue.t,
                  icon: Icons.event_available_outlined,
                  onTap: () => act.placeInPlan([g.key]),
                ),
              ),
            if (act.data.writable)
              _SpanAdd(
                key: Key('span-add-${g.key}'),
                onPicked: (a, b) => act.addSpan(g, a, b),
                near: spans.isEmpty ? null : spans.last.end,
              )
            else if (spans.isEmpty)
              Text('—', style: TextStyle(color: c.faint)),
          ],
        ),
      ],
    );
  }

  /// The rest, by name.
  Widget _more(BuildContext context) {
    final c = AppColors.of(context);
    final g = group;
    final slack = g.slackDays;
    final usual = act.data.paces[g.stageName];
    final held = g.inHand == 0 && g.waiting > 0;
    final open = g.tasks.any((t) => t.isOpen);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Wrap(
          spacing: 20,
          runSpacing: 6,
          children: [
            for (final (k, v) in [
              (S.slack.t, slack == null ? '—' : S.days.f({'n': slack})),
              (S.time.t, formatWorked(g.worked)),
              if (usual != null)
                (
                  S.usual.t,
                  '${_perDay(usual.overall)} · '
                      '${S.recent.t} ${_perDay(usual.recent)}',
                ),
            ])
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
        if (act.data.reader != null && g.dueAt != null) ...[
          Text(S.dueRounds.t, style: TextStyle(fontSize: 12, color: c.muted)),
          DueRevisionList(
            load: () => act.revisions(g),
            current: g.dueAt,
            onEdit: act.when((n, d) => act.editRevision(g, n, d)),
            onRemove: act.when((n) => act.removeRevision(g, n)),
          ),
        ],
        // The cuts' memos, each opening its cut.
        for (final u in cutUnits(g.tasks))
          if (u.first.note case final n?)
            MenuLine(
              key: Key('card-memo-${u.first.id}'),
              icon: Icons.sticky_note_2_outlined,
              word: '${unitText(u)}  $n',
              onTap: () =>
                  unawaited(showCutWindow(context, u, cut: cut, act: act)),
            ),
        if (act.data.writable) ...[
          if (open)
            MenuLine(
              key: Key('hold-${g.key}'),
              icon: held
                  ? Icons.play_circle_outline
                  : Icons.pause_circle_outline,
              word: held ? S.unhold.t : S.hold.t,
              onTap: () => unawaited(act.toggleHold(g.tasks)),
            ),
          MenuLine(
            key: const Key('card-names'),
            icon: Icons.edit_outlined,
            word: S.editNames.t,
            onTap: () => unawaited(act.edit(g.tasks)),
          ),
          MenuLine(
            key: const Key('card-archive'),
            icon: Icons.archive_outlined,
            word: S.archive.t,
            onTap: () => act.archive(g.tasks),
          ),
          MenuLine(
            key: const Key('card-delete'),
            icon: Icons.delete_outline,
            word: S.deleteForever.t,
            color: Theme.of(context).colorScheme.error,
            onTap: () => unawaited(act.delete(g.tasks)),
          ),
        ],
      ],
    );
  }
}

/// How loud a plan's reason is said.
Color planColor(BuildContext context, PlanSignal plan) {
  final c = AppColors.of(context);
  return switch (planTone(plan)) {
    PlanTone.red => c.retake,
    PlanTone.amber => c.submitted,
    PlanTone.none => c.muted,
  };
}

String _perDay(UsualPace p) {
  final d = p.perDay;
  return d == null ? '—' : '${d.toStringAsFixed(1)} cut';
}

/// One cut: the circle, done or not; its name in its status's colour with
/// what is to know of it small beside (its take, the day it was done, a
/// deadline of its own, on hold).
class _CutChip extends StatelessWidget {
  const _CutChip({
    required this.unit,
    required this.lit,
    required this.onDone,
    required this.onName,
  });

  /// The cut's tasks: one, or a shared group's (one chip).
  final List<TaskRow> unit;

  /// Picked, or the one on the timer.
  final bool lit;
  final VoidCallback? onDone;
  final VoidCallback onName;

  static const _height = 40.0;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final t = unit.first;
    final done = t.status == TaskStatus.submitted;
    final off = t.handedOff || t.archived || (t.waiting && t.isOpen);
    final last = t.handedIn[t.take];
    final small = [
      // An older document's cut may have a length.
      if (t.lengthMs != null) formatLength(t.lengthMs),
      if (t.take > 1) 'T${t.take}',
      if (t.archived)
        S.archive.t
      else if (t.handedOff)
        S.dropped.t
      else if (t.waiting && t.isOpen)
        S.hold.t,
      if (done && last != null)
        '${last.toLocal().month}/${last.toLocal().day}'
      else if (t.dueOverridden)
        '~${t.dueAt!.toLocal().month}/${t.dueAt!.toLocal().day}',
    ].join(' · ');
    return Opacity(
      opacity: off ? 0.55 : 1,
      child: Material(
        color: lit ? c.selected : c.panel,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: t.take > 1 && !done ? c.retake : c.line),
          borderRadius: BorderRadius.circular(10),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              label: '${unitText(unit)} ${S.stSubmitted.t}',
              checked: done,
              button: true,
              child: InkWell(
                key: Key('cut-done-${t.id}'),
                onTap: onDone,
                child: SizedBox(
                  width: 38,
                  height: _height,
                  child: Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: done ? scheme.onSurface : null,
                        border: Border.all(
                          width: 1.6,
                          color: done ? scheme.onSurface : c.muted,
                        ),
                      ),
                      child: SizedBox.square(
                        dimension: 20,
                        child: done
                            ? Icon(Icons.check, size: 14, color: scheme.surface)
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Flexible(
              child: InkWell(
                key: Key('cut-${t.id}'),
                onTap: onName,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: _height,
                    minWidth: 40,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(right: 11),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        Flexible(
                          child: FitText(
                            unitText(unit),
                            tooltip: false,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: done ? c.muted : c.ink(t.status),
                              decoration: t.handedOff
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                        ),
                        if (small.isNotEmpty)
                          Text(
                            small,
                            style: TextStyle(fontSize: 11, color: c.muted),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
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
        borderRadius: BorderRadius.circular(10),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: c.line),
            borderRadius: BorderRadius.circular(10),
          ),
          child: SizedBox(
            width: 44,
            height: _CutChip._height,
            child: Icon(Icons.add, size: 18, color: c.muted),
          ),
        ),
      ),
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
