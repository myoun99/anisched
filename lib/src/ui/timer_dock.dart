import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/catalogue_controller.dart';
import '../controllers/timer_cut.dart';
import '../models/number_style.dart';
import '../models/progress.dart';
import 'catalogue_browser.dart';
import 'format.dart';
import 'pick_field.dart';
import 'plan_actions.dart';
import 'text/strings.dart';
import 'time_editor.dart';
import 'timer_bar.dart';

/// The time bar at work: [cut] on it, its buttons and pickers. Built with
/// the shell (its cut follows the cards).
class TimerDock extends StatelessWidget {
  // Never const: every build reads the running timer again.
  // ignore: prefer_const_constructors_in_immutables
  TimerDock({super.key, required this.cut, required this.actions});

  final TimerCut cut;
  final PlanActions actions;

  CatalogueController get _data => cut.data;

  @override
  Widget build(BuildContext context) {
    final timer = cut.timer;
    final id = cut.taskId;
    final target = cut.target;
    return TimerBar(
      running: cut.running,
      task: target?.$1,
      group: target?.$2,
      clock: _data.clock,
      worked: timer == null || id == null ? null : () => timer.workedOn(id),
      onToggle: timer == null || id == null ? null : cut.toggle,
      onPickCut: timer == null ? null : () => _pickCut(context, target?.$1),
      onPickWork: target == null
          ? null
          : () => _browse(context, browsePathTo(target.$2, BrowseLevel.work)),
      onPickEpisode: target == null
          ? null
          : () =>
                _browse(context, browsePathTo(target.$2, BrowseLevel.episode)),
      onPickStage: target == null
          ? null
          : () => _pickStage(context, target.$1, target.$2),
      onStatus: id == null
          ? null
          : actions.when((st) => actions.setTaskStatus(id, st)),
      onEditTime: timer == null || target == null || _data.reader == null
          ? null
          : () => unawaited(
              showTimeEditor(
                context,
                title: taskLabel(target.$1),
                now: _data.clock(),
                edits: TimeEdits(
                  load: () => _data.reader!.intervalsOf(target.$1.id),
                  edit: (i, {start, stop}) {
                    timer.editInterval(i, start: start, stop: stop);
                    _data.touch();
                  },
                  add: (a, b) {
                    timer.addInterval(taskId: target.$1.id, start: a, stop: b);
                    _data.touch();
                  },
                  delete: (i) {
                    timer.deleteInterval(i);
                    _data.touch();
                  },
                ),
              ),
            ),
    );
  }

  /// The time bar's cut: the others of its unit (same work, episode,
  /// part and stage), in cut order, the current one in the middle; with
  /// none on the bar yet, the catalogue to walk down.
  Future<void> _pickCut(BuildContext context, TaskRow? now) async {
    final reader = _data.reader;
    if (reader == null) return;
    if (now == null) return _browse(context, null);
    final rows = sortedByCutNumber(
      [
        now,
        for (final t in await reader.tasksBeside(now.id))
          if (t.groupKey == now.groupKey) t,
      ]..sort((a, b) => (a.cutId ?? 0).compareTo(b.cutId ?? 0)),
      taskLabel,
      _data.store?.settings.cutStyle,
    );
    if (!context.mounted) return;
    // A shared group is one cut here too: its first task, its numbers.
    final units = cutUnits(rows);
    final current = units.firstWhere((u) => u.any((t) => t.id == now.id));
    final picked = await showCenteredPicker<int>(
      context: context,
      title: S.cutName.t,
      current: current.first.id,
      searchable: units.length > 12,
      search: (q) async => [
        for (final u in units)
          if (q.isEmpty || unitText(u).contains(q))
            (value: u.first.id, title: unitText(u), note: null),
      ],
    );
    if (picked != null) cut.pick(picked.value);
  }

  /// The catalogue as a page to walk down (from [start], or the top) to a
  /// cut for the time bar.
  Future<void> _browse(BuildContext context, BrowsePath? start) async {
    final pick = await browseCatalogue(
      context,
      groups: _data.groups,
      clientOf: actions.clientOf,
      start: start,
      cutStyle: _data.store?.settings.cutStyle,
    );
    final to = pick?.cut;
    if (to != null) cut.pick(to.first.id);
  }

  /// Another stage of the same cuts (the same part of the same episode):
  /// the bar moves to the same cut there, else that unit's first.
  Future<void> _pickStage(
    BuildContext context,
    TaskRow now,
    PartGroup g,
  ) async {
    final stages = [
      for (final o in _data.groups)
        if (o.workId == g.workId &&
            o.episodeId == g.episodeId &&
            o.kind == g.kind &&
            o.partId == g.partId)
          o,
    ]..sort((a, b) => a.stagePosition.compareTo(b.stagePosition));
    if (stages.length < 2) return;
    final picked = await showCenteredPicker<String>(
      context: context,
      title: S.stage.t,
      current: g.key,
      searchable: false,
      search: (q) async => [
        for (final o in stages)
          (value: o.key, title: stageText(o.stageName), note: null),
      ],
    );
    if (picked == null || picked.value == g.key) return;
    final to = stages.firstWhere((o) => o.key == picked.value);
    final same = to.tasks.where((t) => t.cutId == now.cutId).firstOrNull;
    final first = same ?? to.tasks.firstOrNull;
    if (first != null) cut.pick(first.id);
  }
}
