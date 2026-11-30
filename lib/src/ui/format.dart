/// Words and number formats the views show. UI-only: the data lane's
/// models stay free of display strings.
library;

import 'package:flutter/foundation.dart';

import '../models/catalogue.dart';
import '../models/progress.dart';
import '../models/number_style.dart';
import '../models/span_length.dart';
import '../models/stage_names.dart';
import 'text/strings.dart';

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
  // Handed in: no deadline to watch any more.
  if (days == null || status.isHanded) {
    return (text: '—', tone: DueTone.none);
  }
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

/// Money with its currency sign and thousands separators: ¥4,500, ₩900,000.
String formatMoney(String currency, int amount) {
  final sign = switch (currency) {
    'JPY' => '¥',
    'KRW' => '₩',
    'USD' => r'$',
    _ => '$currency ',
  };
  final digits = amount.abs().toString();
  final b = StringBuffer(amount < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) b.write(',');
    b.write(digits[i]);
  }
  return '$sign$b';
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

/// Sum of pay per currency, in first-seen order. No conversion.
Map<String, int> totalsByCurrency(Iterable<PartGroup> groups) {
  final out = <String, int>{};
  for (final g in groups) {
    out[g.currency] = (out[g.currency] ?? 0) + g.pay;
  }
  return out;
}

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

/// Cuts not yet submitted ([PartGroup.toSubmit]): 「3 cut」, or 「1건」
/// for items.
String cutsLeftLabel(PartGroup g) => g.kind == GroupKind.items
    ? S.items.f({'n': g.toSubmit})
    : '${g.toSubmit} cut';

/// 「4컷」 for cuts, 「2건」 for items.
String groupCount(PartGroup g) =>
    g.kind == GroupKind.items ? S.items.f({'n': g.total}) : '${g.total} cut';

/// The document's episode style (#·2 by default), kept current by the
/// shell; [episodeShown] reads it.
final episodeStyle = ValueNotifier<NumberStyle>(defaultEpisodeStyle);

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
  final lang = appLang.value;
  if (l.extra case final e?) {
    return switch (e) {
      StageExtra.retake => S.stRetake.t,
      StageExtra.characterDesign => S.charDesign.t,
    };
  }
  final work = _stageWords[l.work!]![lang.index];
  final check = l.check;
  return check == null ? work : '$work/${_checkWords[check]![lang.index]}';
}

/// A role (담당) as shown: one the app seeded and the user has not renamed
/// ([RoleRow.seedKey], a stage axis id) in the screen's language, from
/// the stage words; any other by its name as typed.
String roleText(RoleRow role) {
  final key = role.seedKey;
  if (key == null) return role.name;
  final lang = appLang.value.index;
  for (final w in StageWork.values) {
    if (w.id == key) return _stageWords[w]![lang];
  }
  for (final k in StageCheck.values) {
    if (k.id == key) return _checkWords[k]![lang];
  }
  if (key == StageExtra.characterDesign.id) return S.charDesign.t;
  return role.name;
}

// Anicel's `layerProcessAbbrev` / `layerReviseAbbrev`, in Lang order
// (en, ja, ko, fr, zh-Hans).
const _stageWords = {
  StageWork.conte: ['SB', 'コンテ', '콘티', 'SB', '分镜'],
  StageWork.layout: ['LO', 'LO', 'LO', 'LO', 'LO'],
  StageWork.roughKey: ['RK', 'ラフ原', '러프원', 'RK', '粗原'],
  StageWork.key: ['KEY', '原画', '원화', 'KEY', '原画'],
  StageWork.inbetween: ['IB', '動画', '동화', 'IB', '中割'],
  StageWork.finish: ['FIN', '仕上', '시아게', 'FIN', '上色'],
};

const _checkWords = {
  StageCheck.direction: ['DIR', '演出', '연출', 'DIR', '演出'],
  StageCheck.animationDirector: ['AD', '作監', '작감', 'AD', '作监'],
  StageCheck.chiefAnimationDirector: ['CAD', '総作監', '총작감', 'CAD', '总作监'],
  StageCheck.director: ['DR', '監督', '감독', 'DR', '导演'],
  StageCheck.chiefDirector: ['CD', '総監督', '총감독', 'CD', '总导演'],
  StageCheck.actionAnimationDirector: ['AAD', 'アク作', '액션', 'AAD', '动作'],
  StageCheck.inbetweenCheck: ['IBC', '動検', '동검', 'IBC', '中检'],
  StageCheck.cellCheck: ['CC', 'セル検', '셀검', 'CC', '赛检'],
};

/// [tasks] as the cuts show: a shared (겸용) group of one stage is one
/// ([TaskRow.unitKey]), in the order first seen.
List<List<TaskRow>> cutUnits(Iterable<TaskRow> tasks) {
  final by = <String, List<TaskRow>>{};
  for (final t in tasks) {
    (by[t.unitKey] ??= []).add(t);
  }
  return by.values.toList();
}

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

/// A bar's whole words for a mouse resting on it: its stage, card, count,
/// dates and length — 「원화 · 별빛 정류장 #07 · 4 cut · 11/27(금) → 12/3(목) ·
/// 1주」. Every chart's bars say it the same way.
String barHint(PartGroup g, DateTime start, DateTime end) => [
  stageText(g.stageName),
  '${g.workTitle} ${g.episodeNumber}',
  groupCount(g),
  '${formatDate(start)} → ${formatDate(end)}',
  ?spanLengthText(start, end),
].join(' · ');
