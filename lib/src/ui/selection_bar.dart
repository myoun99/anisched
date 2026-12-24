import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/unit_actions.dart';
import '../models/catalogue.dart';
import '../models/progress.dart';
import 'app_window.dart';
import 'fit_text.dart';
import 'format.dart';
import 'plan_actions.dart';
import 'text/strings.dart';
import 'theme.dart';

/// One thing to do with what is picked; no [go]: not with these.
typedef _Tool = ({
  String key,
  IconData icon,
  String word,
  VoidCallback? go,
  bool danger,
});

/// What to do with the picked tasks, along the screen's foot while
/// picking (docs/redesign): how many, the four things done most by their
/// names — done, the deadline, into the plan or off it, away — and the
/// rest in 「더 보기」; ✕ lets go. The same on every screen.
class SelectionBar extends StatelessWidget {
  const SelectionBar({super.key, required this.act});

  final PlanActions act;

  static _Tool _tool(
    String key,
    IconData icon,
    String word,
    VoidCallback? go, {
    bool danger = false,
  }) => (key: key, icon: icon, word: word, go: go, danger: danger);

  /// The four on the bar.
  List<_Tool> _most(List<TaskRow> picked) {
    final any = picked.isNotEmpty && act.data.writable;
    final done = any && picked.every((t) => t.status == TaskStatus.submitted);
    final away = any && picked.every((t) => t.archived);
    final cards = _cards(picked);
    final placed = any && !cards.any((g) => g.unplanned);
    final keys = [for (final g in cards) g.key];
    return [
      _tool(
        'apply-submitted',
        done ? Icons.undo : Icons.check_circle_outline,
        done ? S.undoDone.t : S.stSubmitted.t,
        any
            ? () {
                act.finish(picked, say: true);
                act.data.selection.clear();
              }
            : null,
      ),
      _tool(
        'pick-due',
        Icons.event_outlined,
        S.due.t,
        any ? () => unawaited(act.dueForPicked()) : null,
      ),
      _tool(
        'pick-plan',
        placed ? Icons.event_busy_outlined : Icons.event_available_outlined,
        placed ? S.offPlan.t : S.putInPlan.t,
        any
            ? () {
                placed ? act.unplan(keys) : act.placeInPlan(keys);
                act.data.selection.clear();
              }
            : null,
      ),
      _tool(
        'pick-archive',
        away ? Icons.unarchive_outlined : Icons.archive_outlined,
        away ? S.unarchive.t : S.archive.t,
        any ? act.archive : null,
      ),
    ];
  }

  /// The picked tasks' cards.
  List<PartGroup> _cards(List<TaskRow> picked) {
    final ids = {for (final t in picked) t.id};
    return [
      for (final g in act.data.groups)
        if (g.tasks.any((t) => ids.contains(t.id))) g,
    ];
  }

  /// The rest, most used first.
  List<_Tool> _rest(List<TaskRow> picked) {
    final any = picked.isNotEmpty && act.data.writable;
    final cuts = pickedCuts(picked).length;
    final share = shareActionFor(picked);
    final open = picked.where((t) => t.status.isOpen);
    final held = open.isNotEmpty && open.every((t) => t.waiting);
    final pulled = any && picked.every((t) => t.handedOff);
    final apart = share == ShareAction.unlink;
    VoidCallback? when(bool can, void Function() go) => can && any ? go : null;
    return [
      _tool(
        'pick-edit',
        Icons.edit_outlined,
        S.editNames.t,
        when(oneBundle(picked), () => unawaited(act.edit())),
      ),
      _tool(
        'pick-share',
        apart ? Icons.link_off : Icons.link,
        apart ? S.unshare.t : S.shared.t,
        when(share != null, act.share),
      ),
      _tool(
        'pick-hold',
        held ? Icons.play_circle_outline : Icons.pause_circle_outline,
        held ? S.unhold.t : S.hold.t,
        when(open.isNotEmpty, () => unawaited(act.toggleHold(picked))),
      ),
      for (final (st, icon) in const [
        (TaskStatus.inProgress, Icons.brush_outlined),
        (TaskStatus.retake, Icons.replay),
        (TaskStatus.received, Icons.inbox_outlined),
      ])
        _tool(
          'apply-${st.dbName}',
          icon,
          st.label,
          when(true, () => act.setStatus(st)),
        ),
      _tool(
        'pick-handed-in',
        Icons.event_available_outlined,
        S.handedIn.t,
        when(
          picked.any((t) => t.handedIn[1] != null),
          () => unawaited(act.handedInForPicked()),
        ),
      ),
      _tool(
        'pick-rename',
        Icons.drive_file_rename_outline,
        S.cutName.t,
        when(cuts == 1, () => unawaited(act.renameCut())),
      ),
      _tool(
        'pick-drop',
        pulled ? Icons.undo : Icons.person_remove_outlined,
        pulled ? S.undoDrop.t : S.dropped.t,
        when(true, act.handOff),
      ),
      _tool(
        'pick-takeout',
        Icons.remove_circle_outline,
        S.takeOut.t,
        when(cuts > 0, act.takeOut),
      ),
      _tool(
        'pick-delete',
        Icons.delete_outline,
        S.deleteForever.t,
        when(true, () => unawaited(act.delete())),
        danger: true,
      ),
    ];
  }

  void _more(BuildContext context, List<TaskRow> picked) => unawaited(
    showAppWindow<void>(
      context,
      key: const Key('pick-window'),
      title: S.items.f({'n': picked.length}),
      builder: (window) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final t in _rest(picked))
            MenuLine(
              key: Key(t.key),
              icon: t.icon,
              word: t.word,
              color: t.danger ? Theme.of(window).colorScheme.error : null,
              onTap: t.go == null
                  ? null
                  : () {
                      Navigator.of(window).pop();
                      t.go!();
                    },
            ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      key: const Key('pick-bar'),
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: ListenableBuilder(
        listenable: act.data.selection,
        builder: (context, _) {
          final picked = act.data.picked;
          return SizedBox(
            height: 52,
            child: Row(
              children: [
                IconButton(
                  key: const Key('pick-clear'),
                  tooltip: S.clear.t,
                  onPressed: act.data.selection.clear,
                  icon: const Icon(Icons.close, size: 20),
                ),
                SizedBox(
                  width: 40,
                  child: FitText(
                    S.items.f({'n': picked.length}),
                    key: const Key('picked-count'),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: picked.isEmpty ? c.faint : null,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                for (final t in _most(picked))
                  Expanded(child: _BarButton(tool: t)),
                Expanded(
                  child: _BarButton(
                    tool: _tool(
                      'pick-more',
                      Icons.more_horiz,
                      S.more.t,
                      picked.isEmpty ? null : () => _more(context, picked),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// An icon over its word, as the tabs below it.
class _BarButton extends StatelessWidget {
  const _BarButton({required this.tool});

  final _Tool tool;

  @override
  Widget build(BuildContext context) {
    final ink = tool.go == null ? AppColors.of(context).faint : null;
    return InkWell(
      key: Key(tool.key),
      onTap: tool.go,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 2,
          children: [
            Icon(tool.icon, size: 20, color: ink),
            FitText(
              tool.word,
              tooltip: false,
              style: TextStyle(fontSize: 11, color: ink),
            ),
          ],
        ),
      ),
    );
  }
}
