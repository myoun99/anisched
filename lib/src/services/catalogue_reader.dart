import 'dart:async';

import '../models/catalogue.dart';
import '../models/dashboard.dart';
import '../models/holidays.dart';
import '../models/lanes.dart';
import '../models/number_style.dart';
import '../models/progress.dart';
import '../models/stats.dart';
import '../models/work_interval.dart';
import '../models/work_time.dart';
import 'catalogue_store.dart';

// The background reader needs isolates and a native SQLite connection;
// the web build reads on the same thread ([SyncCatalogueReader]).
export 'catalogue_reader_background.dart'
    if (dart.library.js_interop) 'catalogue_reader_none.dart';

/// One stretch of timer time within a day.
typedef DayInterval = ({
  DateTime start,
  DateTime end,
  bool running,
  int? workId,
  int? taskId,
});

/// Monthly pay totals per currency (see [CatalogueStore.monthlyTotals]).
typedef MonthlyTotals = Map<String, ({int total, int unpriced})>;

/// Asynchronous reads for the views. The app uses
/// [BackgroundCatalogueReader], which runs every query off the main
/// isolate; writes stay on the main isolate's [CatalogueStore].
abstract interface class CatalogueReader {
  /// See [CatalogueStore.partGroups].
  Future<List<PartStageRow>> partGroups({
    int? workId,
    bool includeDone = false,
    bool includeHandedOff = false,
    bool includeArchived = false,
  });

  /// See [CatalogueStore.today].
  Future<TodayView> today({int horizonDays = 4});

  /// See [CatalogueStore.dashboard].
  Future<Dashboard> dashboard({
    int horizonDays = 4,
    int dueWithinDays = 7,
    int dueLimit = 8,
  });

  /// See [CatalogueStore.monthlyTotals].
  Future<MonthlyTotals> monthlyTotals(int year, int month);

  /// See [CatalogueStore.stagePaces].
  Future<List<StagePace>> stagePaces();

  /// See [CatalogueStore.signals].
  Future<Map<String, GroupSignals>> signals({bool includeDone = false});

  /// See [CatalogueStore.weekHours].
  Future<List<({DateTime day, Duration worked})>> weekHours({DateTime? weekOf});

  /// See [CatalogueStore.dayIntervals].
  Future<List<DayInterval>> dayIntervals({DateTime? day});

  /// See [CatalogueStore.workedOn].
  Future<Map<int, Duration>> workedOn(List<int> taskIds);

  /// See [CatalogueStore.runningTimer].
  Future<WorkInterval?> runningTimer();

  /// See [CatalogueStore.dueRevisions].
  Future<List<DueRevision>> dueRevisions(DueTarget target);

  /// See [CatalogueStore.holding].
  Future<({int inHand, int waiting})> holding();

  /// See [CatalogueStore.lanes].
  Future<List<String?>> lanes();

  /// See [CatalogueStore.intervalsOf].
  Future<List<WorkInterval>> intervalsOf(int taskId);

  /// See [CatalogueStore.tasksBeside].
  Future<List<TaskRow>> tasksBeside(int taskId);

  /// See [CatalogueStore.stats].
  Future<Stats> stats({
    required DateTime from,
    required DateTime to,
    StatsBucket bucket = StatsBucket.week,
    int? clientId,
    int? workId,
  });

  /// Pickers for the input screens: see [CatalogueStore.works],
  /// [CatalogueStore.episodes], [CatalogueStore.parts],
  /// [CatalogueStore.cuts] and [CatalogueStore.clients].
  Future<List<WorkRow>> works();
  Future<List<EpisodeRow>> episodes(int workId);
  Future<List<PartRow>> parts(int episodeId);
  Future<List<CutRow>> cuts(int episodeId, {bool includeArchived = false});
  Future<List<ClientRow>> clients();

  /// See [CatalogueStore.stages], [CatalogueStore.stageKinds] and
  /// [CatalogueStore.workUsesScenes]: a work as the register screen
  /// needs it.
  Future<List<({int id, String name})>> stages(int workId);
  Future<Map<int, StageKind>> stageKinds(int workId);
  Future<bool> workUsesScenes(int workId);

  /// See [CatalogueStore.workSettings]: what a work's ⚙ shows.
  Future<WorkSettings> workSettings(int workId);

  /// See [CatalogueStore.stagesWithWork]: the stages that can only be
  /// hidden, not deleted.
  Future<Set<int>> stagesWithWork(int workId);

  /// See [CatalogueStore.episodeRates]: an episode's rates by stage name.
  Future<Map<String, Rate>> episodeRates(int episodeId);

  /// See [CatalogueStore.presets]: the stage presets with their stages.
  Future<List<PresetRow>> presets();

  /// See [CatalogueStore.taskRows].
  Future<List<TaskRow>> taskRows({
    int? workId,
    bool includeDone = false,
    bool includeHandedOff = false,
    bool includeArchived = false,
  });

  /// See [CatalogueStore.restDays].
  Future<List<EventRow>> restDays({DateTime? from});

  /// See [CatalogueStore.deletionSummary]: what deleting the tasks [ids]
  /// would take away, for the confirmation.
  Future<DeletionSummary> deletionSummary(Iterable<int> ids);

  /// See [CatalogueStore.workTime].
  Future<WorkTime> workTime({
    required DateTime from,
    required DateTime to,
    int? clientId,
    int? workId,
  });

  /// See [CatalogueStore.workDay].
  Future<WorkDayDetail> workDay({DateTime? day, int? clientId, int? workId});

  /// See [CatalogueStore.board]: the cards, signals, lanes and paces in
  /// one round trip and one read.
  Future<ScheduleBoard> board({
    bool includeDone = false,
    bool includeHandedOff = false,
    bool includeArchived = false,
    CalendarBasis basis = CalendarBasis.work,
  });

  /// See [CatalogueStore.calendarLayout].
  Future<({LaneLayout layout, List<String> unplaced})> calendarLayout({
    CalendarBasis basis = CalendarBasis.work,
  });

  /// See [CatalogueStore.hasGroupOrder].
  Future<bool> hasGroupOrder();

  /// See [CatalogueStore.roles].
  Future<List<RoleRow>> roles();

  /// Search for the registration screen: see [CatalogueStore.searchClients],
  /// [CatalogueStore.searchWorks] and [CatalogueStore.searchEpisodes].
  Future<List<ClientRow>> searchClients(String query);
  Future<List<WorkRow>> searchWorks(String query, {int? clientId});
  Future<List<EpisodeRow>> searchEpisodes(int workId, String query);

  /// See [CatalogueStore.timerTarget].
  Future<int?> timerTarget();

  /// See [CatalogueStore.holidays].
  Future<List<Holiday>> holidays({
    required DateTime from,
    required DateTime to,
  });

  /// See [CatalogueStore.events].
  Future<Map<int?, List<EventRow>>> events({
    required DateTime from,
    required DateTime to,
  });

  /// See [CatalogueStore.statsTree].
  Future<StatsNode> statsTree({
    required DateTime from,
    required DateTime to,
    int? clientId,
    int? workId,
  });

  /// See [CatalogueStore.cardEvents].
  Future<Map<String, List<EventRow>>> cardEvents({
    required DateTime from,
    required DateTime to,
  });

  /// See [CatalogueStore.numberStyles].
  Future<({NumberStyle cut, NumberStyle episode})> numberStyles();

  /// See [CatalogueStore.archived].
  Future<List<({ArchiveKind kind, int id, String label, DateTime archivedAt})>>
  archived();

  /// Stops the reader. Pending and later reads fail with [StateError].
  Future<void> close();
}

/// The last answers of the heavy reads (유저 2026-11-30: lighter — a tab
/// shown again, a filter put back, asks what was just answered). An
/// answer is given again while nothing was written ([stamp] the same),
/// the question is the same ([key]: the read and its arguments) and the
/// clock is in the same minute — deadlines, paces and a running timer's
/// time move with the clock, so no answer outlives its minute (nor,
/// then, its day). Answers are shared: treat them as read-only.
class ReadMemo {
  ReadMemo({this.capacity = 8});

  /// How many answers are kept, the least recently asked dropped first.
  final int capacity;

  final _answers =
      <String, ({int stamp, int minute, Future<Object?> answer})>{};

  /// With [reuse], a new answer to a question answered before is passed
  /// through it with the answer before — to hand back the parts that did
  /// not change as the same objects.
  Future<T> remember<T>(
    String key,
    int stamp,
    DateTime now,
    Future<T> Function() read, {
    T Function(T fresh, T previous)? reuse,
  }) {
    final minute = now.millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute;
    final kept = _answers.remove(key);
    if (kept != null && kept.stamp == stamp && kept.minute == minute) {
      _answers[key] = kept; // asked last
      return kept.answer.then((v) => v as T);
    }
    final answer = kept == null || reuse == null
        ? read()
        : _reusing(read(), kept.answer, reuse);
    final entry = (stamp: stamp, minute: minute, answer: answer);
    _answers[key] = entry;
    if (_answers.length > capacity) _answers.remove(_answers.keys.first);
    // A failed read is asked again next time.
    unawaited(
      answer.then<void>(
        (_) {},
        onError: (Object _) {
          if (identical(_answers[key], entry)) _answers.remove(key);
        },
      ),
    );
    return answer;
  }

  static Future<T> _reusing<T>(
    Future<T> read,
    Future<Object?> before,
    T Function(T fresh, T previous) reuse,
  ) async {
    final fresh = await read;
    final Object? previous;
    try {
      previous = await before;
    } on Object {
      return fresh;
    }
    return previous is T ? reuse(fresh, previous) : fresh;
  }

  void clear() => _answers.clear();
}

/// Thrown into a read's future when the query failed in the background.
class CatalogueReadException implements Exception {
  CatalogueReadException(this.message, this.remoteStack);

  final String message;

  /// The stack trace from the background isolate, as text.
  final String remoteStack;

  @override
  String toString() => 'CatalogueReadException: $message';
}

/// Runs reads directly on a [CatalogueStore]: for tests, and the web
/// build (no isolates there). The app on a device reads through
/// [BackgroundCatalogueReader]. With [remember], the heavy reads go
/// through a [ReadMemo] stamped by `CatalogueStore.revision`.
class SyncCatalogueReader implements CatalogueReader {
  SyncCatalogueReader(this.store, {bool remember = false})
    : _memo = remember ? ReadMemo() : null;

  final CatalogueStore store;
  final ReadMemo? _memo;
  bool _closed = false;

  Future<T> _kept<T>(
    String key,
    T Function() read, {
    T Function(T fresh, T previous)? reuse,
  }) {
    final memo = _memo;
    if (memo == null || _closed) return _run(read);
    return memo.remember(
      key,
      store.revision,
      store.clock(),
      () => _run(read),
      reuse: reuse,
    );
  }

  Future<T> _run<T>(T Function() read) {
    if (_closed) return Future.error(StateError('The reader is closed.'));
    return Future.sync(read);
  }

  @override
  Future<List<PartStageRow>> partGroups({
    int? workId,
    bool includeDone = false,
    bool includeHandedOff = false,
    bool includeArchived = false,
  }) => _run(
    () => store.partGroups(
      workId: workId,
      includeDone: includeDone,
      includeHandedOff: includeHandedOff,
      includeArchived: includeArchived,
    ),
  );

  @override
  Future<TodayView> today({int horizonDays = 4}) =>
      _run(() => store.today(horizonDays: horizonDays));

  @override
  Future<Dashboard> dashboard({
    int horizonDays = 4,
    int dueWithinDays = 7,
    int dueLimit = 8,
  }) => _kept(
    'dashboard:$horizonDays:$dueWithinDays:$dueLimit',
    () => store.dashboard(
      horizonDays: horizonDays,
      dueWithinDays: dueWithinDays,
      dueLimit: dueLimit,
    ),
  );

  @override
  Future<MonthlyTotals> monthlyTotals(int year, int month) =>
      _run(() => store.monthlyTotals(year, month));

  @override
  Future<List<StagePace>> stagePaces() => _run(store.stagePaces);

  @override
  Future<Map<String, GroupSignals>> signals({bool includeDone = false}) =>
      _run(() => store.signals(includeDone: includeDone));

  @override
  Future<List<({DateTime day, Duration worked})>> weekHours({
    DateTime? weekOf,
  }) => _run(() => store.weekHours(weekOf: weekOf));

  @override
  Future<List<DayInterval>> dayIntervals({DateTime? day}) =>
      _run(() => store.dayIntervals(day: day));

  @override
  Future<Map<int, Duration>> workedOn(List<int> taskIds) =>
      _run(() => store.workedOn(taskIds));

  @override
  Future<WorkInterval?> runningTimer() => _run(store.runningTimer);

  @override
  Future<List<DueRevision>> dueRevisions(DueTarget target) =>
      _run(() => store.dueRevisions(target));

  @override
  Future<({int inHand, int waiting})> holding() => _run(store.holding);

  @override
  Future<List<String?>> lanes() => _run(store.lanes);

  @override
  Future<List<WorkInterval>> intervalsOf(int taskId) =>
      _run(() => store.intervalsOf(taskId));

  @override
  Future<List<TaskRow>> tasksBeside(int taskId) =>
      _run(() => store.tasksBeside(taskId));

  @override
  Future<Stats> stats({
    required DateTime from,
    required DateTime to,
    StatsBucket bucket = StatsBucket.week,
    int? clientId,
    int? workId,
  }) => _run(
    () => store.stats(
      from: from,
      to: to,
      bucket: bucket,
      clientId: clientId,
      workId: workId,
    ),
  );

  @override
  Future<List<WorkRow>> works() => _run(store.works);

  @override
  Future<List<({int id, String name})>> stages(int workId) =>
      _run(() => store.stages(workId));

  @override
  Future<Map<int, StageKind>> stageKinds(int workId) =>
      _run(() => store.stageKinds(workId));

  @override
  Future<bool> workUsesScenes(int workId) =>
      _run(() => store.workUsesScenes(workId));

  @override
  Future<WorkSettings> workSettings(int workId) =>
      _run(() => store.workSettings(workId));

  @override
  Future<Set<int>> stagesWithWork(int workId) =>
      _run(() => store.stagesWithWork(workId));

  @override
  Future<Map<String, Rate>> episodeRates(int episodeId) =>
      _run(() => store.episodeRates(episodeId));

  @override
  Future<List<PresetRow>> presets() => _run(store.presets);

  @override
  Future<List<TaskRow>> taskRows({
    int? workId,
    bool includeDone = false,
    bool includeHandedOff = false,
    bool includeArchived = false,
  }) => _run(
    () => store.taskRows(
      workId: workId,
      includeDone: includeDone,
      includeHandedOff: includeHandedOff,
      includeArchived: includeArchived,
    ),
  );

  @override
  Future<List<EventRow>> restDays({DateTime? from}) =>
      _run(() => store.restDays(from: from));

  @override
  Future<DeletionSummary> deletionSummary(Iterable<int> ids) =>
      _run(() => store.deletionSummary(ids));

  @override
  Future<List<EpisodeRow>> episodes(int workId) =>
      _run(() => store.episodes(workId));

  @override
  Future<List<PartRow>> parts(int episodeId) =>
      _run(() => store.parts(episodeId));

  @override
  Future<List<CutRow>> cuts(int episodeId, {bool includeArchived = false}) =>
      _run(() => store.cuts(episodeId, includeArchived: includeArchived));

  @override
  Future<List<ClientRow>> clients() => _run(store.clients);

  @override
  Future<List<({ArchiveKind kind, int id, String label, DateTime archivedAt})>>
  archived() => _run(store.archived);

  @override
  Future<bool> hasGroupOrder() => _run(() => store.hasGroupOrder);

  @override
  Future<List<RoleRow>> roles() => _run(store.roles);

  @override
  Future<List<ClientRow>> searchClients(String query) =>
      _run(() => store.searchClients(query));

  @override
  Future<List<WorkRow>> searchWorks(String query, {int? clientId}) =>
      _run(() => store.searchWorks(query, clientId: clientId));

  @override
  Future<List<EpisodeRow>> searchEpisodes(int workId, String query) =>
      _run(() => store.searchEpisodes(workId, query));

  @override
  Future<({NumberStyle cut, NumberStyle episode})> numberStyles() =>
      _run(store.numberStyles);

  @override
  Future<int?> timerTarget() => _run(store.timerTarget);

  @override
  Future<List<Holiday>> holidays({
    required DateTime from,
    required DateTime to,
  }) => _run(() => store.holidays(from: from, to: to));

  @override
  Future<Map<int?, List<EventRow>>> events({
    required DateTime from,
    required DateTime to,
  }) => _run(() => store.events(from: from, to: to));

  @override
  Future<StatsNode> statsTree({
    required DateTime from,
    required DateTime to,
    int? clientId,
    int? workId,
  }) => _kept(
    'statsTree:${from.toIso8601String()}:${to.toIso8601String()}:'
    '$clientId:$workId',
    () =>
        store.statsTree(from: from, to: to, clientId: clientId, workId: workId),
  );

  @override
  Future<Map<String, List<EventRow>>> cardEvents({
    required DateTime from,
    required DateTime to,
  }) => _run(() => store.cardEvents(from: from, to: to));

  @override
  Future<WorkTime> workTime({
    required DateTime from,
    required DateTime to,
    int? clientId,
    int? workId,
  }) => _kept(
    'workTime:${from.toIso8601String()}:${to.toIso8601String()}:'
    '$clientId:$workId',
    () =>
        store.workTime(from: from, to: to, clientId: clientId, workId: workId),
  );

  @override
  Future<WorkDayDetail> workDay({DateTime? day, int? clientId, int? workId}) =>
      _kept(
        'workDay:${day?.toIso8601String()}:$clientId:$workId',
        () => store.workDay(day: day, clientId: clientId, workId: workId),
      );

  @override
  Future<ScheduleBoard> board({
    bool includeDone = false,
    bool includeHandedOff = false,
    bool includeArchived = false,
    CalendarBasis basis = CalendarBasis.work,
  }) => _kept(
    'board:$includeDone:$includeHandedOff:$includeArchived:${basis.name}',
    () => store.board(
      includeDone: includeDone,
      includeHandedOff: includeHandedOff,
      includeArchived: includeArchived,
      basis: basis,
    ),
    reuse: (fresh, previous) => fresh.reusing(previous),
  );

  @override
  Future<({LaneLayout layout, List<String> unplaced})> calendarLayout({
    CalendarBasis basis = CalendarBasis.work,
  }) => _run(() => store.calendarLayout(basis: basis));

  @override
  Future<void> close() async => _closed = true;
}
