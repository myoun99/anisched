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

/// How a rate is applied. Stored as [dbName].
enum RateUnit {
  /// One amount per unit of work (per cut, or per item).
  fixed('fixed'),

  /// Amount per second of the cut's length.
  perSecond('per_second');

  const RateUnit(this.dbName);

  final String dbName;

  static RateUnit fromDb(String s) => values.firstWhere((v) => v.dbName == s);
}

/// How a cut's length is turned into whole seconds for a per-second rate.
/// A user setting; stored as [dbName].
enum SecondsRounding {
  /// No rounding: 3.5 s pays 3.5 seconds.
  exact('exact'),

  /// Any fraction counts as a full second.
  up('up'),

  /// Fractions are dropped.
  down('down'),

  /// Half a second or more counts as a full second. The default.
  nearest('nearest');

  const SecondsRounding(this.dbName);

  final String dbName;

  static SecondsRounding fromDb(String s) =>
      values.firstWhere((v) => v.dbName == s);
}

class Rate {
  const Rate(this.unit, this.amount);

  final RateUnit unit;

  /// Integer amount in the currency's smallest unit.
  final int amount;

  /// The pay for one unit of work, or null when a per-second rate meets a
  /// cut with no length yet. For per-second rates the cut *length* is
  /// rounded to whole seconds by [rounding] before multiplying; with
  /// [SecondsRounding.exact] the length is used as is and only the final
  /// amount rounds half up to the smallest currency unit.
  int? payFor({
    int? lengthMs,
    SecondsRounding rounding = SecondsRounding.nearest,
  }) => switch (unit) {
    RateUnit.fixed => amount,
    RateUnit.perSecond =>
      lengthMs == null ? null : _perSecond(lengthMs, rounding),
  };

  int _perSecond(int lengthMs, SecondsRounding rounding) => switch (rounding) {
    SecondsRounding.exact => (amount * lengthMs + 500) ~/ 1000,
    SecondsRounding.up => amount * ((lengthMs + 999) ~/ 1000),
    SecondsRounding.down => amount * (lengthMs ~/ 1000),
    SecondsRounding.nearest => amount * ((lengthMs + 500) ~/ 1000),
  };

  @override
  bool operator ==(Object other) =>
      other is Rate && other.unit == unit && other.amount == amount;

  @override
  int get hashCode => Object.hash(unit, amount);
}

/// A work's own settings, as its ⚙ shows and edits them (유저
/// 2026-12-01): the currency of its pay, the rate unit preselected when
/// a rate is typed, and its own seconds rounding — null follows the
/// document's ([rounding] is the one in force either way).
typedef WorkSettings = ({
  String currency,
  RateUnit defaultRateUnit,
  SecondsRounding? ownRounding,
  SecondsRounding rounding,
});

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

/// The local-date billing period that closes on [closingDay] of
/// [year]/[month], as `[start, end)`. A null closing day, or one past the
/// month's last day, closes on the last day.
({DateTime start, DateTime end}) billingPeriod(
  int year,
  int month,
  int? closingDay,
) {
  DateTime closeOf(int y, int m) {
    final last = DateTime(y, m + 1, 0).day;
    final d = closingDay == null || closingDay > last ? last : closingDay;
    return DateTime(y, m, d);
  }

  final prevClose = closeOf(year, month - 1);
  final close = closeOf(year, month);
  return (
    start: DateTime(prevClose.year, prevClose.month, prevClose.day + 1),
    end: DateTime(close.year, close.month, close.day + 1),
  );
}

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
