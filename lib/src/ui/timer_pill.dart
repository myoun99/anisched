import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/timer_cut.dart';
import '../core/clock.dart';
import '../models/catalogue.dart';
import '../models/progress.dart';
import 'app_window.dart';
import 'catalogue_browser.dart';
import 'fit_text.dart';
import 'format.dart';
import 'frame.dart';
import 'palette.dart';
import 'plan_actions.dart';
import 'text/strings.dart';
import 'theme.dart';
import 'time_editor.dart';
import 'widgets.dart';

/// The timer, always in sight: a pill at the screen's bottom right
/// ([PillArea]) with ▶/⏸, the cut it is on and the time recorded on it.
/// Dark while it runs. The name or the time opens [showTimerWindow].
class TimerPill extends StatelessWidget {
  const TimerPill({super.key, required this.cut, required this.actions});

  final TimerCut cut;
  final PlanActions actions;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final target = cut.target;
    final run = cut.running;
    final ink = run ? scheme.surface : scheme.onSurface;
    final quiet = run ? scheme.surface.withValues(alpha: 0.72) : c.muted;
    void open() => unawaited(showTimerWindow(context, cut, actions));
    return Material(
      key: const Key('timer-pill'),
      color: run ? scheme.onSurface : c.panel,
      elevation: 3,
      shadowColor: Colors.black54,
      shape: StadiumBorder(side: BorderSide(color: run ? ink : c.line)),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(5),
            child: _Toggle(
              key: const Key('timer-toggle'),
              running: run,
              onTap: target == null ? null : cut.toggle,
              ground: run ? scheme.surface.withValues(alpha: 0.2) : c.panelAlt,
              ink: target == null ? c.faint : ink,
            ),
          ),
          Flexible(
            child: InkWell(
              key: const Key('timer-cut'),
              onTap: cut.timer == null ? null : open,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 190),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 8, 0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              target == null
                                  ? S.pickCut.t
                                  : taskLabel(target.$1),
                              key: const Key('timer-name'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: ink,
                              ),
                            ),
                          ),
                          Icon(Icons.arrow_drop_down, size: 18, color: ink),
                        ],
                      ),
                      if (target case (_, final g))
                        Text(
                          '${g.workTitle} ${g.episodeNumber}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: quiet),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          InkWell(
            key: const Key('timer-time'),
            onTap: cut.timer == null ? null : open,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 18, 0),
              child: SizedBox(
                height: PillArea.height,
                child: Center(
                  child: _Worked(
                    key: const Key('timer-clock'),
                    cut: cut,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: target == null ? c.faint : ink,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    super.key,
    required this.running,
    required this.onTap,
    required this.ground,
    required this.ink,
  });

  final bool running;
  final VoidCallback? onTap;
  final Color ground;
  final Color ink;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: running ? S.timerPause.t : S.timerStart.t,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 42, height: 42),
    style: IconButton.styleFrom(
      backgroundColor: ground,
      disabledBackgroundColor: ground,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    onPressed: onTap,
    icon: Icon(
      running ? Icons.pause_rounded : Icons.play_arrow_rounded,
      size: 24,
      color: ink,
    ),
  );
}

/// The time recorded on the timer's cut, all sessions added up; counts
/// by itself while the timer runs, and stands still otherwise.
class _Worked extends StatefulWidget {
  const _Worked({super.key, required this.cut, required this.style});

  final TimerCut cut;
  final TextStyle style;

  @override
  State<_Worked> createState() => _WorkedState();
}

class _WorkedState extends State<_Worked> {
  Timer? _tick;

  void _sync() {
    if (!widget.cut.running) {
      _tick?.cancel();
      _tick = null;
    } else {
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _sync();
    return Text(
      clockText(widget.cut.worked),
      maxLines: 1,
      softWrap: false,
      style: widget.style.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// 00:00:00 — hours in two digits too: some cuts take many hours.
String clockText(Duration d) =>
    '${d.inHours.toString().padLeft(2, '0')}:'
    '${(d.inMinutes % 60).toString().padLeft(2, '0')}:'
    '${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// The timer's window: the time, 시작 · 멈추기, 완료 (or back to work), the
/// record to fix by hand, then the other cuts to go on with — the nearest
/// deadline first, each card's cuts still in hand. A cut picked stays the
/// window's: it can be started at once.
Future<void> showTimerWindow(
  BuildContext context,
  TimerCut cut,
  PlanActions actions,
) {
  final now = cut.data.clock;
  return showAppWindow<void>(
    context,
    key: const Key('timer-window'),
    title: S.timer.t,
    pinned: (context) => ListenableBuilder(
      listenable: Listenable.merge([cut, cut.data]),
      builder: (context, _) => _Now(cut: cut, actions: actions, now: now),
    ),
    list: (context) => ListenableBuilder(
      listenable: Listenable.merge([cut, cut.data]),
      builder: (context, _) => _Others(cut: cut, actions: actions, now: now),
    ),
  );
}

/// The cut on the timer and what is done with it.
class _Now extends StatelessWidget {
  const _Now({required this.cut, required this.actions, required this.now});

  final TimerCut cut;
  final PlanActions actions;
  final Clock now;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final target = cut.target;
    final run = cut.running;
    final done = target?.$1.status == TaskStatus.submitted;
    final id = target?.$1.id;
    final finish = id == null
        ? null
        : actions.when(
            () => actions.setTaskStatus(
              id,
              done ? TaskStatus.inProgress : TaskStatus.submitted,
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          spacing: 12,
          children: [
            _Worked(
              key: const Key('timer-window-clock'),
              cut: cut,
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: target == null ? c.faint : null,
              ),
            ),
            Expanded(
              child: target == null
                  ? Text(S.pickCut.t, style: TextStyle(color: c.muted))
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FitText(
                          taskLabel(target.$1),
                          key: const Key('timer-window-cut'),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        FitText(
                          unitLine(target.$2),
                          style: TextStyle(fontSize: 12, color: c.muted),
                        ),
                      ],
                    ),
            ),
          ],
        ),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: _Do(
                key: const Key('timer-window-toggle'),
                main: true,
                icon: run ? Icons.pause_rounded : Icons.play_arrow_rounded,
                word: run ? S.timerPause.t : S.timerStart.t,
                onTap: target == null ? null : cut.toggle,
              ),
            ),
            Expanded(
              child: _Do(
                key: Key(done ? 'timer-back' : 'timer-finish'),
                icon: done ? Icons.undo : Icons.check_circle_outline,
                word: done ? S.undoDone.t : S.stSubmitted.t,
                onTap: finish,
              ),
            ),
            Expanded(
              child: _Do(
                key: const Key('timer-record'),
                icon: Icons.edit_calendar_outlined,
                word: S.fixRecord.t,
                onTap: target == null ? null : () => _fix(context, target.$1),
              ),
            ),
          ],
        ),
      ],
    );
  }

  void _fix(BuildContext context, TaskRow task) {
    final timer = cut.timer;
    final reader = cut.data.reader;
    if (timer == null || reader == null) return;
    unawaited(
      showTimeEditor(
        context,
        title: taskLabel(task),
        now: now(),
        edits: TimeEdits(
          load: () => reader.intervalsOf(task.id),
          edit: (i, {start, stop}) {
            timer.editInterval(i, start: start, stop: stop);
            cut.data.touch();
          },
          add: (a, b) {
            timer.addInterval(taskId: task.id, start: a, stop: b);
            cut.data.touch();
          },
          delete: (i) {
            timer.deleteInterval(i);
            cut.data.touch();
          },
        ),
      ),
    );
  }
}

/// A button of the window, its word fitted: three share a phone's width.
class _Do extends StatelessWidget {
  const _Do({
    super.key,
    required this.icon,
    required this.word,
    required this.onTap,
    this.main = false,
  });

  final IconData icon;
  final String word;
  final VoidCallback? onTap;
  final bool main;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = AppColors.of(context);
    return FilledButton(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        backgroundColor: main ? scheme.onSurface : c.panelAlt,
        foregroundColor: main ? scheme.surface : scheme.onSurface,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: main ? BorderSide.none : BorderSide(color: c.line),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 5,
        children: [
          Icon(icon, size: 18),
          Flexible(child: FitText(word, tooltip: false)),
        ],
      ),
    );
  }
}

/// The cuts to go on with: a card a block, its cuts in hand as chips.
class _Others extends StatelessWidget {
  const _Others({required this.cut, required this.actions, required this.now});

  final TimerCut cut;
  final PlanActions actions;
  final Clock now;

  Future<void> _find(BuildContext context) async {
    final pick = await browseCatalogue(
      context,
      groups: cut.data.groups,
      clientOf: actions.clientOf,
      cutStyle: cut.data.store?.settings.cutStyle,
    );
    final to = pick?.cut;
    if (to != null) cut.pick(to.first.id);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final cards = cutsToGoOn(cut.data.groups);
    final at = now();
    final current = cut.taskId;
    return ListView.builder(
      key: const Key('timer-others'),
      padding: EdgeInsets.fromLTRB(
        18,
        0,
        18,
        18 + MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: cards.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Row(
            children: [
              Expanded(
                child: Text(
                  S.otherCuts.t,
                  style: TextStyle(fontSize: 12, color: c.muted),
                ),
              ),
              HeadButton(
                key: const Key('timer-browse'),
                icon: Icons.search,
                word: S.findCut.t,
                onTap: () => unawaited(_find(context)),
              ),
            ],
          );
        }
        final (:group, :units) = cards[i - 1];
        final due = dueLabel(group.dueAt, at, group.status);
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              Row(
                spacing: 8,
                children: [
                  // Edged: a pale stage's colour shows too.
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: stageColor(group.stageName),
                      border: Border.all(color: c.line),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: const SizedBox.square(dimension: 12),
                  ),
                  Expanded(
                    child: FitText(
                      unitLine(group),
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  Text(
                    due.text,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: due.tone == DueTone.late
                          ? Theme.of(context).colorScheme.error
                          : c.muted,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final u in units)
                    InkWell(
                      key: Key('timer-pick-${u.first.id}'),
                      borderRadius: BorderRadius.circular(5),
                      onTap: () => cut.pick(u.first.id),
                      child: CutBlock(
                        picked: u.any((t) => t.id == current),
                        children: [Text(unitText(u))],
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
