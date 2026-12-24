import '../models/catalogue.dart';
import 'catalogue_store.dart';
import 'device_settings.dart';
import 'work_timer.dart';

/// Fills [store] with a small example catalogue — five works, a dozen
/// cards in every state, a storyboard and characters — so a first look
/// (the web preview's 「예시 데이터 넣기」) and the widget tests have
/// something to show.
/// Deadlines are relative to [now] (end of that local day). Written
/// through the stores' own API, like the user's own entries.
///
/// The names are in [lang] (유저 2026-12-02: the site's screenshots in
/// five languages); numbers, dates and the catalogue's shape are the same
/// in every language. Stage names stay the seeded ones — the screens
/// label them in the user's language.
///
/// [timer]: also the last two weeks of timer records ([_fillTimer]).
void fillSample(
  CatalogueStore store,
  DateTime now, {
  required LanguageChoice lang,
  bool timer = true,
}) {
  final words = sampleWords(lang);
  now = now.toLocal();
  DateTime at(int days) =>
      DateTime(now.year, now.month, now.day + days, 23, 59);
  // Received on different days, so the bars run side by side.
  DateTime on(int days) => DateTime(now.year, now.month, now.day + days);

  int stage(int workId, String name) =>
      store.stages(workId).firstWhere((s) => s.name == name).id;

  int ms(String sec) {
    final p = sec.split('+');
    return int.parse(p[0]) * 1000 + (int.parse(p[1]) * 1000 / 24).round();
  }

  /// cuts: (number, status, take, length, own due in days or null);
  /// [from]: the day the part came in; [plan]: the user's own dates when
  /// not that day to the deadline, none unless [planned].
  void part(
    int workId,
    int episodeId,
    String label,
    String stageName,
    int due,
    List<(String, TaskStatus, int, String, int?)> cuts, {
    required int from,
    (int, int)? plan,
    bool planned = true,
  }) {
    final s = stage(workId, stageName);
    final partId = store.addPart(
      episodeId,
      label,
      plannedCutCount: cuts.length,
    );
    store
      ..setPartDue(partId, s, at(due))
      ..setPartKickoff(partId, s, on(from));
    if (planned) {
      final (first, last) = plan ?? (from, due);
      store.setPartPlan(partId, s, start: on(first), end: at(last));
    }
    for (final (number, status, take, len, own) in cuts) {
      final cutId = store.addCut(
        episodeId,
        number,
        lengthMs: ms(len),
        partId: partId,
      );
      final task = store.addTask(
        s,
        cutId: cutId,
        dueAt: own == null ? null : at(own),
      );
      for (var t = 2; t <= take; t++) {
        store.requestRetake(task);
      }
      store.setStatus(task, status);
    }
  }

  const r = TaskStatus.received;
  const w = TaskStatus.inProgress;
  const s = TaskStatus.submitted;
  const t = TaskStatus.retake;

  // Each client its own colour, so the views show what colours do.
  final sky = store.addClient(words.clients.$1, color: 0xFF5B8DEF);
  final works = store.addClient(words.clients.$2, color: 0xFFF29A4B);
  final motion = store.addClient(words.clients.$3, color: 0xFF4CB782);

  final star = store.createWork(words.works.$1, clientId: sky);
  final star7 = store.addEpisode(star, '#07');
  part(star, star7, 'B', 'LO', -6, from: -12, [
    ('C030', s, 1, '2+06', null),
    ('C031', s, 1, '1+12', null),
    ('C032', s, 2, '5+00', null),
    ('C033', w, 1, '3+00', null),
  ]);
  part(star, star7, 'A', '원화', 0, from: -5, [
    ('C012', w, 1, '3+12', null),
    ('C014', r, 1, '2+00', null),
    ('C015', t, 2, '4+06', null),
    ('C021', w, 1, '1+18', 2),
  ]);
  part(
    star,
    star7,
    'C',
    'LO',
    4,
    [
      ('C044', t, 3, '2+18', 1),
      ('C045', r, 1, '0+18', null),
      ('C046', w, 1, '3+06', null),
      ('C047', r, 1, '2+12', null),
      ('C048', s, 1, '1+06', null),
    ],
    from: -2,
    plan: (-1, 6),
  );
  final star8 = store.addEpisode(star, '#08');
  // Two cards wait to be planned (the strip under the work chart).
  part(star, star8, 'A', 'LO', 10, from: 7, planned: false, [
    ('C005', r, 1, '2+00', null),
    ('C006', r, 1, '3+12', null),
    ('C009', r, 1, '1+06', null),
  ]);

  final riko = store.createWork(words.works.$2, clientId: works);
  final riko11 = store.addEpisode(riko, '#11');
  part(riko, riko11, 'B', '원화/작감', 1, from: -3, [
    ('C108', s, 1, '3+18', null),
    ('C109', t, 2, '2+00', -1),
    ('C110', s, 1, '1+00', null),
    ('C115', w, 1, '2+06', null),
  ]);
  part(riko, riko11, 'C', '원화', 5, from: 3, [
    ('C140', r, 1, '2+12', null),
    ('C141', r, 1, '1+18', null),
  ]);
  final riko12 = store.addEpisode(riko, '#12');
  part(riko, riko12, 'A', 'LO', 8, from: 6, [
    ('C010', r, 1, '4+00', null),
    ('C011', r, 1, '2+06', null),
    ('C013', r, 1, '3+00', null),
    ('C018', r, 1, '1+12', null),
  ]);

  final wolf = store.createWork(words.works.$3, clientId: sky);
  final movie = store.addEpisode(wolf, words.movie);
  part(wolf, movie, 'A', '원화', 3, from: -2, [
    ('C0290', s, 2, '4+00', null),
    ('C0291', t, 2, '3+06', null),
    ('C0295', w, 1, '2+12', null),
  ]);
  part(wolf, movie, 'B', 'LO', 12, from: 7, planned: false, [
    ('C0410', r, 1, '5+00', null),
    ('C0412', r, 1, '2+18', null),
  ]);

  /// An item card (콘티, characters): its items, each a task.
  void items(
    int workId,
    int episodeId,
    String stageName,
    int due,
    List<(String, TaskStatus)> names, {
    required int from,
  }) {
    final st = stage(workId, stageName);
    for (final (name, status) in names) {
      final task = store.addTask(
        st,
        itemId: store.addItem(episodeId, st, name),
        dueAt: at(due),
      );
      store
        ..setTaskKickoff(task, on(from))
        // The items of a stage share one plan: the card's.
        ..setTaskPlan(task, start: on(from), end: at(due))
        ..setStatus(task, status);
    }
  }

  final mv = store.createWork(words.works.$4, clientId: motion);
  final mvEp = store.addEpisode(mv, 'MV');
  items(mv, mvEp, '콘티', 6, [(words.storyboard, w)], from: -4);

  final garden = store.createWork(words.works.$5, clientId: motion);
  final pv = store.addEpisode(garden, 'PV');
  items(garden, pv, '캐릭터디자인', 9, [
    (words.characters.$1, r),
    (words.characters.$2, r),
    (words.characters.$3, r),
  ], from: 2);

  // Events: one at a time of day, two all day.
  store
    ..addEvent(
      episodeId: star7,
      date: at(2),
      timeMinutes: 14 * 60,
      title: words.events.$1,
    )
    ..addEvent(episodeId: riko11, date: at(5), title: words.events.$2)
    ..addEvent(episodeId: movie, date: at(1), title: words.events.$3);

  if (timer) _fillTimer(store, now);

  // Shown as 「자동 정렬」 leaves it: rows by deadline, bars in free lanes.
  store
    ..clearGroupOrder()
    ..clearLanePins();
}

/// The example catalogue's names in one language: three clients, five
/// works, the film's episode label, the storyboard item, three characters
/// (character design items) and three events
/// (recording, delivery, animation meeting). All made up — no real
/// company or title.
typedef SampleWords = ({
  (String, String, String) clients,
  (String, String, String, String, String) works,
  String movie,
  String storyboard,
  (String, String, String) characters,
  (String, String, String) events,
});

/// [SampleWords] for each language the app ships: the one table.
SampleWords sampleWords(LanguageChoice lang) => switch (lang) {
  LanguageChoice.en => (
    clients: ('Studio Sora', 'AniWorks', 'Motion Lab'),
    works: (
      'Starlight Station',
      'Magical Girl Riko',
      'Forest of the Blue Wolf',
      'At Summer\'s End',
      'Garden of the Wind',
    ),
    movie: 'Film',
    storyboard: 'Storyboard',
    characters: ('Heroine', 'Rival', 'Cat'),
    events: ('Voice recording', 'Delivery', 'Animation meeting'),
  ),
  LanguageChoice.ja => (
    clients: ('スタジオそら', 'アニワークス', 'モーションラボ'),
    works: ('星明かりの停留所', '魔法少女リコ', '青い狼の森', '夏の終わりに', '風の庭'),
    movie: '劇場版',
    storyboard: '絵コンテ',
    characters: ('主人公', 'ライバル', 'ネコ'),
    events: ('アフレコ', '納品', '作画打ち合わせ'),
  ),
  LanguageChoice.ko => (
    clients: ('스튜디오 하늘', '애니웍스', '모션랩'),
    works: ('별빛 정류장', '마법소녀 리코', '푸른 늑대의 숲', '여름 끝에서', '바람의 정원'),
    movie: '극장판',
    storyboard: '콘티',
    characters: ('주인공', '라이벌', '고양이'),
    events: ('아후레코', '납품', '작화 회의'),
  ),
  LanguageChoice.fr => (
    clients: ('Studio Ciel', 'AniWorks', 'Motion Lab'),
    works: (
      'La Station des étoiles',
      'Riko, magical girl',
      'La Forêt du loup bleu',
      'À la fin de l\'été',
      'Le Jardin du vent',
    ),
    movie: 'Film',
    storyboard: 'Storyboard',
    characters: ('Héroïne', 'Rivale', 'Chat'),
    events: ('Doublage', 'Livraison', 'Réunion animation'),
  ),
  LanguageChoice.zhHans => (
    clients: ('天空工作室', '动画工坊', '动态实验室'),
    works: ('星光车站', '魔法少女莉子', '蓝狼之森', '在夏末', '风之庭园'),
    movie: '剧场版',
    storyboard: '分镜',
    characters: ('主角', '对手', '猫'),
    events: ('配音', '交付', '作画会议'),
  ),
  LanguageChoice.device => throw ArgumentError.value(
    lang,
    'lang',
    'a language the app ships, not the device\'s choice',
  ),
};

/// The last two weeks of timer records (유저 2026-11-30: the 「작업 시간」
/// card had nothing to show): the days before today, stages, works and
/// clients mixed, one night stretch over the day start, a little time on
/// no task, and one day off without work.
void _fillTimer(CatalogueStore store, DateTime now) {
  final tasks = store.taskRows(includeDone: true);
  // One task of every work × stage, in the catalogue's order.
  final picks = {for (final t in tasks.reversed) (t.workId, t.stageName): t.id}
      .values
      .toList()
      .reversed
      .toList();
  if (picks.isEmpty) return;
  final dayStart = store.settings.dayStartMinutes;
  DateTime local(int daysAgo, int hour, [int minute = 0]) =>
      DateTime(now.year, now.month, now.day - daysAgo, hour, minute);

  const dayOff = 5;
  final rows = <(DateTime, int, int?)>[]; // start, minutes, task
  for (var ago = 13; ago >= 1; ago--) {
    if (ago == dayOff) continue;
    rows
      ..add((local(ago, 10), 80 + ago * 37 % 70, picks[ago % picks.length]))
      ..add((
        local(ago, 14, 30),
        60 + ago * 53 % 120,
        picks[(ago * 2 + 1) % picks.length],
      ));
    if (ago.isEven) {
      rows.add((
        local(ago, 20),
        45 + ago * 11 % 60,
        picks[ago ~/ 2 % picks.length],
      ));
    }
  }
  rows
    // Late work that runs over the day start: both days get their share.
    ..add((
      DateTime(now.year, now.month, now.day - 3, 0, dayStart - 120),
      180,
      picks.first,
    ))
    ..add((local(2, 17, 30), 30, null)); // the timer left on no task
  final timer = WorkTimerStore(store.db, clock: () => now);
  store.batch(() {
    store.addRestDays(local(dayOff, 0));
    for (final (start, minutes, task) in rows) {
      try {
        timer.addInterval(
          taskId: task,
          start: start,
          stop: start.add(Duration(minutes: minutes)),
        );
      } on IntervalOverlapException {
        // The document already has time there: its own record stays.
      }
    }
  });
}
