/// Domain values for the work catalogue. Pure Dart — no database, no UI.
library;

/// Where a task stands. Stored as [dbName].
/// In flow order: received → in progress → submitted (finished, out of the
/// user's hands); a retake comes back after it. 2026-11-28 유저: 완료와 제출
/// 합침 — one status, not two. 2026-11-29 유저: its name on screen is
/// **「완료」** (pressed as each cut is finished; handing in to production
/// happens in batches and is not tracked); [submitted] and `submitted_at`
/// are only the internal names, kept to avoid a migration.
enum TaskStatus {
  received('received'),
  inProgress('in_progress'),
  submitted('submitted'),
  retake('retake');

  const TaskStatus(this.dbName);

  final String dbName;

  static TaskStatus fromDb(String s) => values.firstWhere((v) => v.dbName == s);
}

/// The factory stage list, as first seeded into the default stage preset.
/// The user edits the preset; new works copy the preset, not this list.
/// Names follow `stage_names.dart` (「work/checker」).
const List<String> defaultStageNames = [
  '콘티',
  '콘티/감독',
  'LO',
  'LO/연출',
  'LO/작감',
  'LO/총작감',
  '원화',
  '원화/연출',
  '원화/작감',
  '원화/총작감',
  '동화',
  '동화/동검',
  '시아게',
  '시아게/셀검',
  '리테이크',
  '캐릭터디자인',
];

/// A key that sorts cut and episode numbers naturally: digit runs are
/// zero-padded so "C2" < "C10" < "C10A", case is ignored.
String naturalSortKey(String label) =>
    label.trim().toLowerCase().replaceAllMapped(
      RegExp(r'\d+'),
      (m) => m[0]!.replaceFirst(RegExp('^0+(?=.)'), '').padLeft(10, '0'),
    );

// ---- where a working day begins: the one place (a ratchet holds it) ----

/// When the working day named by the local date [day] begins: days begin
/// [dayStartMinutes] after midnight (0 = midnight).
DateTime workDayStart(DateTime day, int dayStartMinutes) => DateTime(
  day.year,
  day.month,
  day.day,
).add(Duration(minutes: dayStartMinutes));

/// The working day (a local date) [t] belongs to: before the day start
/// it is still the day before.
DateTime workDayOf(DateTime t, int dayStartMinutes) {
  final local = t.toLocal();
  final midnight = DateTime(local.year, local.month, local.day);
  return local.isBefore(workDayStart(midnight, dayStartMinutes))
      ? DateTime(local.year, local.month, local.day - 1)
      : midnight;
}

/// The local `[start, end)` of the working day [date] falls on.
({DateTime start, DateTime end}) dayRange(DateTime date, int dayStartMinutes) {
  final day = workDayOf(date, dayStartMinutes);
  return (
    start: workDayStart(day, dayStartMinutes),
    end: workDayStart(
      DateTime(day.year, day.month, day.day + 1),
      dayStartMinutes,
    ),
  );
}

/// [at] moved to the working day [day] (a local date), its time within
/// its own working day kept: what a corrected hand-in date becomes. One
/// rule, so a late-night hand-in stays on the day it is moved to.
DateTime movedToWorkDay(DateTime at, DateTime day, int dayStartMinutes) {
  final into = at.difference(dayRange(at, dayStartMinutes).start);
  return workDayStart(
    DateTime(day.year, day.month, day.day),
    dayStartMinutes,
  ).add(into);
}

/// What `CatalogueStore.deleteTasks` would take away, for the confirmation
/// before it: the tasks, the cuts, episodes and works left empty by them,
/// and the timer time recorded on the tasks, in whole minutes.
/// A role (담당): a named set of stages. [seedKey] marks one the app
/// seeded and the user has not renamed — the screens name it by the key
/// in the user's language; null shows [name] as typed.
typedef RoleRow = ({int id, String name, String? seedKey, List<String> stages});

/// A stage preset; [seedKey] as for [RoleRow] (`basic` for 기본).
typedef PresetRow = ({
  int id,
  String name,
  String? seedKey,
  bool isDefault,

  /// Its stage names, in order.
  List<String> stages,
});

typedef DeletionSummary = ({
  int tasks,
  int cuts,
  int episodes,
  int works,
  int timerMinutes,
});

/// How a stage's work is registered (유저 2026-11-29): per cut, or as a
/// list of named items (콘티 · characters for 캐릭터디자인).
enum StageKind {
  cut,
  item;

  static StageKind fromDb(Object? v) => v == 'item' ? item : cut;
}

/// A stage made with [name] takes this kind until the user changes it: 콘티
/// and 캐릭터디자인 are items, every other stage is per cut.
StageKind defaultStageKind(String name) =>
    const {'콘티', '캐릭터디자인'}.contains(name) ? StageKind.item : StageKind.cut;

/// What can be archived (hidden, restorable). Archiving hides everything
/// beneath it in the views; restoring brings it back as it was.
enum ArchiveKind {
  work('works'),
  episode('episodes'),
  part('parts'),
  cut('cuts'),
  item('items'),
  task('tasks'),

  /// A stage of one work: hidden from pickers; its tasks stay visible.
  stage('work_stages');

  const ArchiveKind(this.table);

  /// The table holding this kind; internal to the data layer.
  final String table;
}
