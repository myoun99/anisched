import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/timer_cut.dart';
import '../models/catalogue.dart';
import '../models/progress.dart';
import 'app_window.dart';
import 'due_button.dart';
import 'format.dart';
import 'instant.dart';
import 'plan_actions.dart';
import 'text/strings.dart';
import 'theme.dart';
import 'timer_pill.dart';
import 'widgets.dart';

/// Everything of one cut in one window (docs/redesign): start, done, its
/// record; the day each take was done; a retake come; its names, dates,
/// hold and the rest, each by its name. It follows the document, and stays
/// while the filter hides the cut it just finished.
Future<void> showCutWindow(
  BuildContext context,
  List<TaskRow> unit, {
  required TimerCut cut,
  required PlanActions act,
}) {
  final id = unit.first.id;
  return showAppWindow<void>(
    context,
    key: const Key('cut-window'),
    title: unitText(unit),
    builder: (context) => ListenableBuilder(
      listenable: Listenable.merge([cut, act.data]),
      builder: (context, _) {
        final at = act.data.taskOf(id);
        // The unit as it is now (its card's), else as it was opened.
        final now = at == null
            ? unit
            : cutUnits(at.$2.tasks)
                      .where((u) => u.any((t) => t.id == id))
                      .firstOrNull ??
                  [at.$1];
        return _CutWindow(unit: now, card: at?.$2, cut: cut, act: act);
      },
    ),
  );
}

class _CutWindow extends StatelessWidget {
  const _CutWindow({
    required this.unit,
    required this.card,
    required this.cut,
    required this.act,
  });

  final List<TaskRow> unit;
  final PartGroup? card;
  final TimerCut cut;
  final PlanActions act;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = unit.first;
    final done = t.status == TaskStatus.submitted;
    final runs = cut.runsOn(unit);
    final write = act.data.writable;
    final isCut = t.cutId != null;
    // What takes the cut off this window closes it first: its notice, with
    // the way back, is then in sight.
    VoidCallback leaving(void Function() go) => () {
      Navigator.of(context).pop();
      go();
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Text(
          [
            if (card case final g?) unitLine(g),
            t.status.label,
            if (t.lengthMs != null) formatLength(t.lengthMs),
          ].join(' · '),
          style: TextStyle(fontSize: 12, color: c.muted),
        ),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: WideButton(
                key: const Key('cut-start'),
                // A done cut is opened for its dates, or to take it back.
                main: !done,
                icon: runs ? Icons.pause_rounded : Icons.play_arrow_rounded,
                word: runs ? S.timerPause.t : S.timerStart.t,
                onTap: cut.timer == null
                    ? null
                    : (runs ? cut.toggle : () => cut.start(t.id)),
              ),
            ),
            Expanded(
              child: WideButton(
                key: const Key('cut-finish'),
                icon: done ? Icons.undo : Icons.check_circle_outline,
                word: done ? S.undoDone.t : S.stSubmitted.t,
                onTap: act.when(() => act.finish(unit)),
              ),
            ),
          ],
        ),
        MenuLine(
          key: const Key('cut-record'),
          icon: Icons.edit_calendar_outlined,
          word: S.fixRecord.t,
          note: formatWorked(t.worked),
          onTap: cut.timer == null ? null : () => fixRecord(context, cut, t),
        ),
        for (final MapEntry(key: take, value: at)
            in t.handedIn.entries.toList()
              ..sort((a, b) => a.key.compareTo(b.key)))
          DueButton(
            key: Key('handed-${t.id}-$take'),
            title: S.handedIn.t,
            due: at,
            onPicked: act.when((d) => act.setHandedIn(t, take, d)),
            child: LineFace(
              icon: Icons.event_available_outlined,
              word: take == 1 ? S.handedIn.t : 'T$take ${S.handedIn.t}',
              note: formatDate(at),
            ),
          ),
        if (write) ...[
          if (done)
            MenuLine(
              key: const Key('cut-retake'),
              icon: Icons.replay,
              word: S.gotRetake.t,
              onTap: () => act.retake(unit),
            ),
          _Memo(key: ValueKey('memo-${t.id}'), task: t, act: act),
          if (isCut) ...[
            MenuLine(
              key: const Key('cut-rename'),
              icon: Icons.drive_file_rename_outline,
              word: S.name.t,
              note: unitText(unit),
              onTap: unit.length == 1
                  ? () => unawaited(act.renameCut(unit))
                  : null,
            ),
            MenuLine(
              key: const Key('cut-part'),
              icon: Icons.segment,
              word: S.changePart.t,
              note: t.partLabel == null
                  ? S.noPart.t
                  : S.partTitle.f({'p': t.partLabel}),
              onTap: () => unawaited(act.changePart(unit)),
            ),
          ],
          MenuLine(
            key: const Key('cut-due'),
            icon: Icons.event_outlined,
            word: S.due.t,
            note: t.dueAt == null ? '—' : formatDate(t.dueAt),
            onTap: () => unawaited(act.dueForPicked(unit)),
          ),
          if (t.isOpen)
            MenuLine(
              key: const Key('cut-hold'),
              icon: t.waiting
                  ? Icons.play_circle_outline
                  : Icons.pause_circle_outline,
              word: t.waiting ? S.unhold.t : S.hold.t,
              note: t.waiting
                  ? [
                      ?t.waitReason,
                      if (t.waitUntil case final u?) formatDate(u),
                    ].join(' · ')
                  : null,
              onTap: () => unawaited(act.toggleHold(unit)),
            ),
          if (isCut)
            MenuLine(
              key: const Key('cut-share'),
              icon: t.sharedHeadCutId != null ? Icons.link_off : Icons.link,
              word: t.sharedHeadCutId != null ? S.unshare.t : S.shared.t,
              onTap: () => t.sharedHeadCutId != null
                  ? act.share(unit)
                  : unawaited(act.shareWith(unit)),
            ),
          MenuLine(
            key: const Key('cut-drop'),
            icon: t.handedOff ? Icons.undo : Icons.person_remove_outlined,
            word: t.handedOff ? S.undoDrop.t : S.dropped.t,
            onTap: leaving(() => act.handOff(unit)),
          ),
          if (isCut)
            MenuLine(
              key: const Key('cut-takeout'),
              icon: Icons.remove_circle_outline,
              word: S.takeOut.t,
              onTap: leaving(() => act.takeOut(unit)),
            ),
          MenuLine(
            key: const Key('cut-archive'),
            icon: t.archived
                ? Icons.unarchive_outlined
                : Icons.archive_outlined,
            word: t.archived ? S.unarchive.t : S.archive.t,
            onTap: leaving(() => act.archive(unit)),
          ),
          MenuLine(
            key: const Key('cut-delete'),
            icon: Icons.delete_outline,
            word: S.deleteForever.t,
            color: Theme.of(context).colorScheme.error,
            onTap: leaving(() => unawaited(act.delete(unit))),
          ),
        ],
      ],
    );
  }
}

/// The cut's memo, written when the field is left.
class _Memo extends StatefulWidget {
  const _Memo({super.key, required this.task, required this.act});

  final TaskRow task;
  final PlanActions act;

  @override
  State<_Memo> createState() => _MemoState();
}

class _MemoState extends State<_Memo> {
  late final _text = TextEditingController(text: widget.task.note ?? '');
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _keep();
    });
  }

  void _keep() => widget.act.setNote(widget.task, _text.text);

  @override
  void dispose() {
    // Closed with the field still open (✕, back): kept all the same, once
    // this frame is over.
    final (act, task, text) = (widget.act, widget.task, _text.text);
    if (text.trim() != (task.note ?? '')) {
      scheduleMicrotask(() => act.setNote(task, text));
    }
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: const Key('cut-memo'),
    controller: _text,
    focusNode: _focus,
    onTapOutside: unfocusOutside,
    minLines: 1,
    maxLines: 4,
    decoration: InputDecoration(
      isDense: true,
      labelText: S.memo.t,
      prefixIcon: const Icon(Icons.sticky_note_2_outlined, size: 20),
    ),
  );
}
