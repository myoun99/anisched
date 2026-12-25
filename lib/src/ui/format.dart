/// Words and number formats the views show. UI-only: the data lane's
/// models stay free of display strings.
library;

import '../controllers/episode_style.dart';
import '../models/catalogue.dart';
import '../models/progress.dart';
import '../models/number_style.dart';
import '../models/span_length.dart';
import '../models/stage_names.dart';
import 'text/strings.dart';

export '../controllers/episode_style.dart';

extension TaskStatusLabel on TaskStatus {
  String get label => switch (this) {
    TaskStatus.received => S.stReceived.t,
    TaskStatus.inProgress => S.stInProgress.t,
    TaskStatus.submitted => S.stSubmitted.t,
    TaskStatus.retake => S.stRetake.t,
  };
}

/// How a deadline label looks: only a missed deadline stands out.
enum DueTone { none, quiet, late }

/// The production deadline as one short label as of [now]: 「D-3」,
/// 「D-day」, or 「D+2」 once it has passed. The user's own plan never
/// changes this label. Handed-over work never looks late.
({String text, DueTone tone}) dueLabel(
  DateTime? dueAt,
  DateTime now,
  TaskStatus status, {
  int dayStartMinutes = 0,
}) => dueLabelFromDays(
  dueAt == null ? null : dueInDays(dueAt, now, dayStartMinutes),
  status,
);

/// Days to a deadline as one token: 「D-3」, 「D-day」, past it 「D+2」.
/// Every deadline on screen is written by this.
String dueDaysText(int days) =>
    days < 0 ? 'D+${-days}' : (days == 0 ? 'D-day' : 'D-$days');

/// [dueLabel] from days already counted (negative = late, null = none).
({String text, DueTone tone}) dueLabelFromDays(int? days, TaskStatus status) {
  // Handed in: no deadline to watch any more, only that it is done.
  if (status.isHanded) return (text: S.stSubmitted.t, tone: DueTone.none);
  if (days == null) return (text: '—', tone: DueTone.none);
  final text = dueDaysText(days);
  final late = days < 0 && status.isOpen;
  return (text: text, tone: late ? DueTone.late : DueTone.quiet);
}

/// Cut length as 「초+코마」 at 24 frames a second, e.g. 3+12.
String formatLength(int? ms) {
  if (ms == null) return '—';
  final frames = (ms * 24 + 500) ~/ 1000;
  return '${frames ~/ 24}+${(frames % 24).toString().padLeft(2, '0')}';
}

/// Time worked, in hours and minutes: 「3시간 20분」 · 「3時間20分」 · 「3h 20m」;
/// nothing worked is 「0분」. The app's one way to say a time worked (유저
/// 2026-11-30) — but for a running clock and a cell too narrow for words.
String formatWorked(Duration d) {
  final m = d.inMinutes;
  if (m <= 0) return S.lenMinutes.f({'n': 0});
  return unitsText([(m ~/ 60, S.lenHours), (m % 60, S.lenMinutes)]);
}

/// Counted units side by side, the ones that are 0 left out: 「3시간 20분」 ·
/// 「2주 2일」. The one way a length — of days or of time — is put
/// together. Hours and minutes sit tight in Japanese and Chinese
/// (3時間20分); everything else keeps a space.
String unitsText(List<(int, S)> units) {
  final tight =
      (appLang.value == Lang.ja || appLang.value == Lang.zhHans) &&
      units.any((u) => u.$2 == S.lenHours);
  return [
    for (final (n, unit) in units)
      if (n > 0) unit.f({'n': n}),
  ].join(tight ? '' : ' ');
}

/// How long ago [then] was at [now]: 「방금」, 「5분 전」, 「3시간 전」,
/// 「2일 전」 — the largest whole unit.
String agoText(DateTime then, DateTime now) {
  final d = now.difference(then);
  if (d.inMinutes < 1) return S.justNow.t;
  final v = d.inHours < 1
      ? unitsText([(d.inMinutes, S.lenMinutes)])
      : d.inDays < 1
      ? unitsText([(d.inHours, S.lenHours)])
      : unitsText([(d.inDays, S.lenDays)]);
  return S.agoText.f({'v': v});
}

/// 「11/28(토)」 in local time.
String formatDate(DateTime? d) {
  if (d == null) return '—';
  final l = d.toLocal();
  final wd = weekdayNames()[l.weekday - 1];
  return switch (appLang.value) {
    Lang.fr => '${l.day}/${l.month} $wd',
    Lang.en => '${l.month}/${l.day} $wd',
    _ => '${l.month}/${l.day}($wd)',
  };
}

/// Days [a] to [b]: 「12/3(목) ~ 12/5(토)」, one day alone.
String daysText(DateTime a, DateTime b) =>
    a == b ? formatDate(a) : '${formatDate(a)} ~ ${formatDate(b)}';

/// 「B파트」, 「파트 없음」 for an episode's loose cuts, or the items' labels.
///
/// Every screen names a unit through this one function. A part-less unit
/// reads as its cut range (C001~C050, C060~C102) — 「파트 없음」 told
/// nothing (v8).
String groupTitle(PartGroup g) => switch (g.kind) {
  GroupKind.part => S.partTitle.f({'p': g.partLabel}),
  GroupKind.noPart => g.cutsLabel.isEmpty ? S.noPart.t : g.cutsLabel,
  GroupKind.items =>
    g.itemLabels.isEmpty ? S.storyboard.t : g.itemLabels.join(', '),
};

/// The small line under a unit's name: its part and cut range (「A파트 ·
/// C012~C021」); a part-less unit's cut range alone; the items' labels.
String partCutsLine(PartGroup g) => switch (g.kind) {
  GroupKind.part =>
    g.cutsLabel.isEmpty ? groupTitle(g) : '${groupTitle(g)} · ${g.cutsLabel}',
  GroupKind.noPart => g.cutsLabel,
  GroupKind.items => groupTitle(g),
};

/// A card on one line: 「별빛 정류장 #07 · A파트 · 원화」.
String unitLine(PartGroup g) => [
  '${g.workTitle} ${g.episodeNumber}',
  if (g.kind == GroupKind.part) groupTitle(g),
  stageText(g.stageName),
].join(' · ');

/// Cuts not yet submitted ([PartGroup.toSubmit]): 「3 cut」, or 「1건」
/// for items.
String cutsLeftLabel(PartGroup g) => g.kind == GroupKind.items
    ? S.items.f({'n': g.toSubmit})
    : '${g.toSubmit} cut';

/// 「4컷」 for cuts, 「2건」 for items.
String groupCount(PartGroup g) =>
    g.kind == GroupKind.items ? S.items.f({'n': g.total}) : '${g.total} cut';

/// How an episode number the user is typing will read once stored (「7」
/// → 「#07」; a name such as 「SP」 as typed). The store keeps the value.
String episodeShown(String typed) =>
    shownNumber(storedNumber(typed, episodeStyle.value), episodeStyle.value);

/// A task's own name: its cut number or item label.
String taskLabel(TaskRow t) => t.cutNumber ?? t.itemLabel ?? '';

/// The deadline signal as one label; only [DueLate] stands out.
({String text, bool late, bool quiet}) dueSignalLabel(DueSignal s) =>
    switch (s) {
      DueSubmitted() => (text: S.stSubmitted.t, late: false, quiet: true),
      DueNone() => (text: '—', late: false, quiet: true),
      DueLate(:final days) => (
        text: dueDaysText(-days),
        late: true,
        quiet: false,
      ),
      DueDaysLeft(:final days) => (
        text: dueDaysText(days),
        late: false,
        quiet: false,
      ),
    };

/// How loud a plan signal is: a red or yellow dot, or nothing.
enum PlanTone { none, amber, red }

PlanTone planTone(PlanSignal s) => switch (s) {
  PlanOver() || PlanHard() => PlanTone.red,
  PlanLateStart() || PlanTight() => PlanTone.amber,
  PlanNotStarted() || PlanNone() => PlanTone.none,
};

/// Why the plan dot shows, for the opened details; null when it does not.
String? planReason(PlanSignal s) => switch (s) {
  PlanOver() => S.planOver.t,
  PlanHard() => S.planHard.t,
  PlanLateStart() => S.planLateStart.t,
  PlanTight() => S.planTight.t,
  PlanNotStarted() || PlanNone() => null,
};

/// A stage as the screens show it, in the user's language — Anicel's own
/// short names for the work and checker axes (原画/作監, KEY/AD, 원화/작감);
/// a name the user typed stays as typed. The one place a stage is named.
String stageText(String stored) {
  final l = stageLabelOf(stored);
  if (l == null) return stored;
  if (l.extra case final e?) {
    return switch (e) {
      StageExtra.retake => S.stRetake.t,
      StageExtra.characterDesign => S.charDesign.t,
    };
  }
  final work = _stageWords[l.work!]!.t;
  final check = l.check;
  return check == null ? work : '$work/${_checkWords[check]!.t}';
}

/// A stage preset as shown: the one the app seeded and the user has not
/// renamed ([PresetRow.seedKey]) in the screen's language.
String presetText(String name, String? seedKey) =>
    seedKey == 'basic' ? S.presetBasic.t : name;

/// A role (담당) as shown: one the app seeded and the user has not renamed
/// ([RoleRow.seedKey], a stage axis id) in the screen's language, from
/// the stage words; any other by its name as typed.
String roleText(RoleRow role) {
  final key = role.seedKey;
  if (key == null) return role.name;
  for (final w in StageWork.values) {
    if (w.id == key) return _stageWords[w]!.t;
  }
  for (final k in StageCheck.values) {
    if (k.id == key) return _checkWords[k]!.t;
  }
  if (key == StageExtra.characterDesign.id) return S.charDesign.t;
  return role.name;
}

// Each stage's short name in the language table.
const _stageWords = {
  StageWork.conte: S.sgConte,
  StageWork.layout: S.sgLayout,
  StageWork.roughKey: S.sgRoughKey,
  StageWork.key: S.sgKey,
  StageWork.inbetween: S.sgInbetween,
  StageWork.finish: S.sgFinish,
};

const _checkWords = {
  StageCheck.direction: S.ckDirection,
  StageCheck.animationDirector: S.ckAnimationDirector,
  StageCheck.chiefAnimationDirector: S.ckChiefAnimationDirector,
  StageCheck.director: S.ckDirector,
  StageCheck.chiefDirector: S.ckChiefDirector,
  StageCheck.actionAnimationDirector: S.ckActionAnimationDirector,
  StageCheck.inbetweenCheck: S.ckInbetweenCheck,
  StageCheck.cellCheck: S.ckCellCheck,
};

/// A cut as shown: a shared group's numbers joined, 「C012/C013」.
String unitText(List<TaskRow> unit) => unit.map(taskLabel).join('/');

/// [start]..[end]'s length in every unit it fills ([spanLength]), in the
/// screen's language: 「2주 2일」 · 「2週 2日」 · 「2w 2d」. Null for one day
/// or a missing date. The bars and the details' date rows alike.
String? spanLengthText(DateTime? start, DateTime? end) {
  if (start == null || end == null) return null;
  final l = spanLength(start.toLocal(), end.toLocal());
  if (l == null) return null;
  return unitsText([
    (l.years, S.lenYears),
    (l.months, S.lenMonths),
    (l.weeks, S.lenWeeks),
    (l.days, S.lenDays),
  ]);
}

/// The 「보기」 window's counts of days at once, by the round length each
/// stands for: 「2주」 · 「1개월」 · 「3개월」 · 「1년」.
Map<int, String> daysAtOnce() => {
  14: unitsText([(2, S.lenWeeks)]),
  31: unitsText([(1, S.lenMonths)]),
  92: unitsText([(3, S.lenMonths)]),
  365: unitsText([(1, S.lenYears)]),
};

/// A bar's whole words for a mouse resting on it: its stage, card, count,
/// dates and length — 「원화 · 별빛 정류장 #07 · 4 cut · 11/27(금) → 12/3(목) ·
/// 1주」. Every chart's bars say it the same way.
String barHint(PartGroup g, DateTime start, DateTime end) => [
  stageText(g.stageName),
  '${g.workTitle} ${g.episodeNumber}',
  groupCount(g),
  '${formatDate(start)} → ${formatDate(end)}',
  ?spanLengthText(start, end),
  if (g.done) S.stSubmitted.t,
].join(' · ');
