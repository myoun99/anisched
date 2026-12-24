import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/progress.dart';
import '../services/device_settings.dart';
import '../services/work_timer.dart';
import 'catalogue_controller.dart';

/// Where the timer's pill floats, on every screen; a device choice: main
/// keeps it.
final pillPlace = ValueNotifier<PillPlace>(defaultPillPlace);

/// The cut on the timer: the one the timer runs on, else the one last
/// put there (kept in the document, back at the next start, paused).
class TimerCut extends ChangeNotifier {
  TimerCut(this.data, this.timer) {
    _task = timer?.running()?.taskId;
    if (_task == null) unawaited(_restore());
  }

  final CatalogueController data;

  /// The timer's store; null: no timer.
  WorkTimerStore? timer;

  bool _disposed = false;

  /// The task the timer last ran on, for resume.
  int? _task;

  /// The bar's task: the running one, else the last.
  int? get taskId => timer?.running()?.taskId ?? _task;

  bool get running => timer?.running() != null;

  /// Recorded on the bar's cut so far, the running stretch included.
  Duration get worked => switch ((timer, taskId)) {
    (final t?, final id?) => t.workedOn(id),
    _ => Duration.zero,
  };

  Future<void> _restore() async {
    final id = await data.reader?.timerTarget();
    if (id != null && !_disposed && _task == null) {
      _task = id;
      notifyListeners();
    }
  }

  /// The bar's cut when the cards hide it, and the read it came from.
  TaskRow? _row;
  ({int id, int loads})? _asked;

  Future<void> _read(({int id, int loads}) ask) async {
    final rows = await data.reader?.taskRows(includeDone: true);
    final row = rows?.where((t) => t.id == ask.id).firstOrNull;
    if (!_disposed && _asked == ask && row != null) {
      _row = row;
      notifyListeners();
    }
  }

  /// The bar's cut and its unit — from the cards, or (when the filter
  /// hides it, e.g. just submitted) from the document, read off the main
  /// isolate: the bar keeps its cut (the last one read, until the answer
  /// comes).
  (TaskRow, PartGroup)? get target {
    final id = taskId;
    if (id == null) return null;
    for (final g in data.groups) {
      for (final t in g.tasks) {
        if (t.id == id) return (t, g);
      }
    }
    final ask = (id: id, loads: data.loads);
    if (_asked != ask) {
      _asked = ask;
      unawaited(_read(ask));
    }
    final row = _row;
    return row == null || row.id != id ? null : (row, PartGroup([row]));
  }

  /// Starts or stops the timer on the bar's cut.
  void toggle() {
    final id = taskId;
    if (timer == null || id == null) return;
    timer!.toggle(taskId: id);
    _task = id;
    notifyListeners();
  }

  /// Puts a cut on the bar. Recording starts only when the user chose
  /// that in settings; otherwise the bar waits, paused.
  void pick(int taskId) {
    final timer = this.timer;
    if (timer == null) return;
    timer.selectionChanged(
      taskId,
      autoStart: data.store?.settings.timerAutoStart ?? false,
    );
    // Remembered for the next start (not started then, by itself).
    data.store?.setTimerTarget(taskId);
    _task = taskId;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Cards with cuts still in hand and those cuts (a shared group one),
/// the nearest deadline first, no deadline last: what the timer can go on
/// with.
List<({PartGroup group, List<List<TaskRow>> units})> cutsToGoOn(
  List<PartGroup> groups,
) {
  final cards = [
    for (final g in groups)
      if (g.live)
        (
          group: g,
          units: [
            for (final u in cutUnits(g.tasks))
              if (u.any((t) => t.isOpen && !t.handedOff && !t.archived)) u,
          ],
        ),
  ];
  final order = {for (final (i, x) in cards.indexed) x.group.key: i};
  return cards..sort((a, b) {
    final (x, y) = (a.group.dueAt, b.group.dueAt);
    final c = x == null || y == null
        ? (x == null ? 1 : 0) - (y == null ? 1 : 0)
        : x.compareTo(y);
    return c != 0 ? c : order[a.group.key]! - order[b.group.key]!;
  });
}
