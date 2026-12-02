// The site's screenshots (anisched-site, as Anicel's): the app on a
// 1600×900 desktop, light, the example document, in each of the five
// languages. Not part of `flutter test` (it only runs test/). Run:
//   flutter test tool/capture/site_shots_test.dart
// PNGs land in build/site-shots/<lang>/<n>-<name>.png, and each scene's
// one-line caption, in every language, in build/site-shots/captions.json.
// SCENES=schedule,plan limits the run.
import 'dart:convert';
import 'dart:io';

import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/work_timer.dart';
import 'package:anisched/src/ui/palette.dart';
import 'package:anisched/src/ui/shell.dart';
import 'package:anisched/src/ui/text/strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'capture_test.dart'
    show
        Scenario,
        byKeyPrefix,
        loadFonts,
        now,
        prepareClients,
        prepareSpans,
        scenarios,
        shoot;

// A desktop window a little under full HD: the example's rows fill it.
const size = Size(1600, 900);

/// The works in their own colours and with their clients, as a user's
/// document reads.
void dressed(CatalogueStore store) {
  // Two events in the screen's language (set before the document is
  // prepared): a recording session and a meeting.
  prepareClients(
    store,
    events: switch (appLang.value) {
      Lang.en => ['Dubbing', 'Meeting'],
      Lang.ja => ['アフレコ', '打ち合わせ'],
      Lang.ko => ['더빙', '회의'],
      Lang.fr => ['Doublage', 'Réunion'],
      Lang.zhHans => ['配音', '会议'],
    },
  );
  final works = store.works();
  store
    ..setWorkColor(works[0].id, colorPresets[7].toARGB32())
    ..setWorkColor(works[1].id, colorPresets[1].toARGB32());
}

/// The work plan with its periods (two rounds on a card) and room for
/// them: lines enough, placed afresh, so at most one bar overflows
/// (「겹치면 넘침」 shown once, not a wall of red rows).
void planned(CatalogueStore store) {
  dressed(store);
  prepareSpans(store);
  store
    ..settings.parallelLanes = 5
    ..clearLanePins();
}

/// The time bar running: a cut of the first card, started 47 minutes
/// before [now].
void timing(CatalogueStore store) {
  dressed(store);
  final task = store.partGroups().first.tasks.first.id;
  WorkTimerStore(
    store.db,
    clock: () => now.subtract(const Duration(minutes: 47)),
  ).start(taskId: task);
  store.setTimerTarget(task);
}

/// One scene: the capture scenario it plays ([scenarios], or its own),
/// the document's preparation, and its caption in each language
/// (en, ja, ko, fr, zh-Hans — the app's words).
typedef Scene = ({
  String base,
  AppView? view,
  Scenario? act,
  void Function(CatalogueStore)? prepare,
  List<String> caption,
});

final scenes = <String, Scene>{
  'schedule': (
    base: 'timeline',
    view: null,
    act: null,
    prepare: (s) {
      timing(s);
      prepareSpans(s);
    },
    caption: [
      'Schedule: every card\'s production dates as bars, rest days and events on the ruler',
      'スケジュール表：カードの制作日程をバーで。休日と予定は目盛りに',
      '스케줄표: 카드마다 제작 일정을 막대로, 쉬는 날과 일정은 눈금에',
      'Planning : les dates de production de chaque carte en barres, repos et événements sur la règle',
      '日程表：每张卡片的制作日程以条形显示，休息日和事件标在刻度上',
    ],
  ),
  'plan': (
    base: 'site-plan',
    view: AppView.work,
    act: settle,
    prepare: planned,
    caption: [
      'Work plan: your own periods on parallel lines; what does not fit goes to overflow',
      '作業予定表：自分の作業期間を並行ラインに。入りきらないものは溢れへ',
      '작업 예정표: 내 작업 기간을 병행 라인에, 넘치는 것은 넘침으로',
      'Plan de travail : vos périodes sur des lignes parallèles ; le surplus va au débordement',
      '工作计划表：自己的工作期间排在并行线上，放不下的进入溢出',
    ],
  ),
  'register': (
    base: 'register-grid',
    view: null,
    act: null,
    prepare: dressed,
    caption: [
      'Add: pick the work, episode and stages, then cuts by range, one by one or shared',
      '登録：作品・話数・工程を選び、カットを範囲で・一つずつ・兼用で',
      '등록: 작품·화·공정을 고르고 컷을 범위로, 하나씩, 겸용으로',
      'Ajouter : choisissez l\'œuvre, l\'épisode et les étapes, puis les plans par plage, un à un ou partagés',
      '登记：选择作品、集数和工序，按范围、逐个或兼用添加镜头',
    ],
  ),
  'list': (
    base: 'details-open',
    view: null,
    act: null,
    prepare: dressed,
    caption: [
      'List: each card\'s deadline and pace at a glance; open it for dates, plan and cuts',
      'リスト：カードごとの締切とペースを一目で。開くと日程・予定・カット',
      '목록: 카드마다 마감과 속도를 한눈에, 펼치면 일정·계획·컷',
      'Liste : l\'échéance et le rythme de chaque carte ; ouvrez-la pour les dates, le plan et les plans',
      '列表：一眼看到每张卡片的截止和进度，展开查看日程、计划和镜头',
    ],
  ),
  'time': (
    base: 'stats-time',
    view: null,
    act: null,
    prepare: dressed,
    caption: [
      'Work time: hours by day, week or month against your daily goal; a day opens into its stretches',
      '作業時間：日・週・月ごとの時間を一日の目標と。日を開くと内訳',
      '작업 시간: 일·주·월별 시간을 하루 목표와 함께, 하루를 펼치면 내역',
      'Temps de travail : heures par jour, semaine ou mois face à l\'objectif ; un jour s\'ouvre en détail',
      '工作时间：按日、周、月对照每日目标，展开某天查看明细',
    ],
  ),
  'dashboard': (
    base: 'dashboard',
    view: null,
    act: null,
    prepare: dressed,
    caption: [
      'Dashboard: today\'s work, what is due next and the week\'s time on one screen',
      'ダッシュボード：今日の作業・次の締切・今週の時間を一画面に',
      '대시보드: 오늘 할 일, 다가오는 마감, 이번 주 시간을 한 화면에',
      'Tableau de bord : le travail du jour, les prochaines échéances et le temps de la semaine',
      '仪表板：今天的工作、即将到来的截止和本周时间尽在一屏',
    ],
  ),
  'year': (
    base: 'year-view',
    view: null,
    act: null,
    prepare: dressed,
    caption: [
      'Year view: the whole year of the schedule, a band a year',
      '年表示：スケジュールを一年まるごと、年ごとの帯で',
      '연 보기: 스케줄을 한 해 통째로, 해마다 한 띠',
      'Vue annuelle : toute l\'année du planning, une bande par année',
      '年视图：整年日程，一年一条',
    ],
  ),
  'stages': (
    base: 'settings-stages',
    view: AppView.settings,
    act: openStageLists,
    prepare: null,
    caption: [
      'Stages: a work\'s stage list and the stages you take on, edited line by line',
      '工程：作品の工程リストと担当する工程を一行ずつ編集',
      '공정: 작품의 공정 목록과 내가 맡는 공정을 한 줄씩 편집',
      'Étapes : la liste d\'étapes d\'une œuvre et vos étapes, modifiées ligne par ligne',
      '工序：逐行编辑作品的工序列表和我负责的工序',
    ],
  ),
};

Future<void> settle(WidgetTester t, Size size) => t.pumpAndSettle();

/// Settings, scrolled to 공정 with the first role's stages open.
Future<void> openStageLists(WidgetTester t, Size size) async {
  await t.pumpAndSettle();
  final roles = find.byKey(const Key('stage-roles'));
  await t.ensureVisible(roles);
  await t.pumpAndSettle();
  final line = find.descendant(of: roles, matching: byKeyPrefix('roles-line-'));
  await t.tap(line.first);
  await t.pumpAndSettle();
  await Scrollable.ensureVisible(
    t.element(find.byKey(const Key('stage-presets'))),
    alignment: 0.05,
  );
  await t.pumpAndSettle();
}

/// The site's language folders, in its order.
const langs = {
  Lang.ja: 'ja',
  Lang.ko: 'ko',
  Lang.en: 'en',
  Lang.fr: 'fr',
  Lang.zhHans: 'zhHans',
};

void main() {
  final out = Directory('build/site-shots')..createSync(recursive: true);
  setUpAll(loadFonts);
  final only = Platform.environment['SCENES']?.split(',').toSet();

  // The captions, a scene's in each language, for the site.
  test('captions', () {
    File('${out.path}/captions.json').writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({
        for (final (i, MapEntry(key: name, value: scene))
            in scenes.entries.indexed)
          '${i + 1}-$name': {
            for (final MapEntry(key: lang, value: dir) in langs.entries)
              dir: scene.caption[lang.index],
          },
      }),
    );
  });

  for (final (i, MapEntry(key: name, value: scene)) in scenes.entries.indexed) {
    if (only != null && !only.contains(name)) continue;
    final (view, act) = scenarios[scene.base] ?? (scene.view!, scene.act!);
    for (final MapEntry(key: lang, value: dir) in langs.entries) {
      testWidgets(
        '${i + 1}-$name $dir',
        (t) => shoot(
          t,
          base: scene.base,
          view: scene.view ?? view,
          act: scene.act ?? act,
          size: size,
          dark: false,
          lang: lang,
          prepare: scene.prepare,
          file: File('${out.path}/$dir/${i + 1}-$name.png'),
        ),
      );
    }
  }
}
