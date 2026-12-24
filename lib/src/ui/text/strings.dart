/// The app's words in its five languages. Every piece of screen text goes
/// through [S]; short tokens everyone reads (`cut`, `D-3`, `IN 12/10`) and
/// names the user typed stay as they are.
///
/// Industry terms follow Japanese studio usage (原画 · 作監 · LO · 絵コンテ)
/// and their usual equivalents elsewhere. Role and stage names are the
/// user's own data and are not translated.
library;

import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';

import '../../services/device_settings.dart';

/// A language the app ships.
enum Lang {
  en('en', 'English'),
  ja('ja', '日本語'),
  ko('ko', '한국어'),
  fr('fr', 'Français'),
  zhHans('zh', '简体中文');

  const Lang(this.code, this.native);

  /// Language code for [Locale].
  final String code;

  /// The same language as the device settings and the data side name it.
  LanguageChoice get choice => LanguageChoice.values.byName(name);

  /// The language's own name, as the picker shows it.
  final String native;

  Locale get locale => this == zhHans
      ? const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans')
      : Locale(code);

  /// The first of [preferred] the app ships, else English.
  static Lang forLocales(Iterable<Locale> preferred) {
    for (final l in preferred) {
      for (final g in values) {
        if (g.code == l.languageCode) return g;
      }
    }
    return en;
  }
}

/// The language the screens show. Korean until the app resolves the
/// device's (tests read Korean).
final appLang = ValueNotifier<Lang>(Lang.ko);

/// This device's language choice (「기기」 follows the device). main.dart
/// saves it; the app resolves [appLang] from it.
final languageSetting = ValueNotifier<LanguageChoice>(LanguageChoice.device);

/// The language [choice] means on a device preferring [device].
Lang resolveLang(LanguageChoice choice, Iterable<Locale> device) =>
    switch (choice) {
      LanguageChoice.device => Lang.forLocales(device),
      LanguageChoice.en => Lang.en,
      LanguageChoice.ja => Lang.ja,
      LanguageChoice.ko => Lang.ko,
      LanguageChoice.fr => Lang.fr,
      LanguageChoice.zhHans => Lang.zhHans,
    };

/// Screen words: English, Japanese, Korean, French, Simplified Chinese.
/// `{name}` marks a value filled in by [f].
enum S {
  // Views.
  viewList('List', 'リスト', '목록', 'Liste', '列表'),
  viewRegister('Add', '登録', '등록', 'Ajouter', '登记'),
  viewSettings('Settings', '設定', '설정', 'Réglages', '设置'),
  viewStats('Stats', '統計', '통계', 'Stats', '统计'),

  // The frame: the menu, the schedule's two shapes, the timer's window.
  menu('Menu', 'メニュー', '메뉴', 'Menu', '菜单'),
  close('Close', '閉じる', '닫기', 'Fermer', '关闭'),
  back('Back', '戻る', '뒤로', 'Retour', '返回'),
  companiesWorks(
    'Clients and titles',
    '会社と作品',
    '회사와 작품',
    'Clients et œuvres',
    '公司与作品',
  ),
  workNoun('Work', '作業', '작업', 'Travail', '工作'),
  eventNoun('Event', 'イベント', '이벤트', 'Événement', '事件'),
  chooseX('Choose: {x}', '{x}を選んでください', '{x} 고르기', 'Choisir : {x}', '选择{x}'),
  writeX('Write: {x}', '{x}を書いてください', '{x} 적기', 'Écrire : {x}', '填写{x}'),
  putInPlan('Plan it', '予定に入れる', '예정에 놓기', 'Planifier', '排入计划'),
  offPlan('Off plan', '予定から外す', '예정에서 빼기', 'Déplanifier', '移出计划'),
  pickSeveral('Pick several', '複数選択', '여러 개 고르기', 'Choisir plusieurs', '多选'),
  archiveBox('Archive', '保管箱', '보관함', 'Archives', '归档箱'),
  shapeBars('Bars', 'バー', '막대', 'Barres', '条形'),
  // The 「보기」 window's groups.
  view('View', '表示', '보기', 'Affichage', '显示'),
  viewShape('Shape', '形', '모양', 'Forme', '样式'),
  daysShown('Days at once', '一画面に', '한 화면에', 'Jours visibles', '一屏显示'),
  dateLayout('Dates', '日付の並べ方', '날짜 펼치기', 'Dates', '日期排列'),
  order('Order', '並び順', '순서', 'Ordre', '顺序'),
  zoomIn('Zoom in', '拡大', '확대', 'Agrandir', '放大'),
  zoomOut('Zoom out', '縮小', '축소', 'Réduire', '缩小'),
  timer('Timer', 'タイマー', '타이머', 'Minuteur', '计时器'),
  timerStart('Start', '開始', '시작', 'Démarrer', '开始'),
  timerPause('Pause', '一時停止', '멈추기', 'Pause', '暂停'),
  pickCut('Pick a cut', 'カットを選ぶ', '컷 고르기', 'Choisir un cut', '选择 cut'),
  otherCuts('Other cuts', '他のカット', '다른 컷 고르기', 'Autres cuts', '其他 cut'),
  findCut('Find a cut', 'カットを探す', '컷 찾기', 'Chercher un cut', '查找 cut'),
  fixRecord('Fix time', '記録を直す', '기록 고치기', 'Corriger', '修改记录'),
  finishAll('All done', 'すべて完了', '전부 완료', 'Tout terminer', '全部完成'),
  startWork('Start', '作業開始', '작업 시작', 'Commencer', '开始工作'),
  gotRetake('Retake came', 'リテイク受取', '리테이크 받음', 'Retake reçu', '收到返修'),
  changePart('Change part', 'パートを変更', '파트 바꾸기', 'Changer de partie', '更换部分'),
  editNames('Edit names', '名前を編集', '이름 고치기', 'Modifier les noms', '修改名称'),
  fitToDue(
    'Place to the deadline',
    '締切に合わせて置く',
    '마감에 맞춰 놓기',
    "Caler sur l'échéance",
    '按截止安排',
  ),
  leftN('{n} left', '残り {n}', '{n} 남음', '{n} restants', '剩 {n}'),
  perDayN('{n} a day', '1日 {n}', '하루 {n}', '{n} par jour', '每天 {n}'),
  allFinished('All done', 'すべて終わりました', '모두 끝났습니다', 'Tout est terminé', '全部完成'),
  undoDone('Not done', '完了を取消', '완료 취소', 'Rouvrir', '取消完成'),

  // Task status.
  stReceived('Received', '受取', '받음', 'Reçu', '已收到'),
  stInProgress('In progress', '作業中', '작업중', 'En cours', '进行中'),
  stSubmitted('Done', '完了', '완료', 'Terminé', '完成'),
  stRetake('Retake', 'リテイク', '리테이크', 'Retake', '返修'),

  // Counts and dates.
  days('{n}d', '{n}日', '{n}일', '{n} j', '{n}天'),
  items('{n}', '{n}件', '{n}건', '{n}', '{n}项'),
  monthLabel('{m}', '{m}月', '{m}월', '{m}', '{m}月'),
  today('Today', '今日', '오늘', "Aujourd'hui", '今天'),
  tomorrow('Tomorrow', '明日', '내일', 'Demain', '明天'),
  dashAsk('To do today', '今日の分', '오늘 할 컷', "À faire aujourd'hui", '今天要做'),
  dashHanded('Done today', '今日の完了', '오늘 완료', "Terminés aujourd'hui", '今天完成'),
  dashWorked('Worked today', '今日の作業', '오늘 작업', "Travail aujourd'hui", '今天工作'),
  dashTodayPlan(
    'Planned today',
    '今日の作業予定',
    '오늘 작업 예정',
    "Prévu aujourd'hui",
    '今天计划',
  ),
  dashPlanned('planned', '予定', '예정', 'prévu', '计划'),
  dashPast('Overdue', '締切を過ぎたもの', '마감 지남', 'En retard', '已逾期'),
  dashDue('Due soon', 'もうすぐ締切', '곧 마감', 'Bientôt dus', '即将截止'),
  dashAgenda(
    'Today · tomorrow',
    '今日・明日',
    '오늘·내일',
    "Aujourd'hui · demain",
    '今天·明天',
  ),
  dashAttention('Needs a look', '要確認', '주의', 'À surveiller', '需注意'),
  dashWeek('This week', '今週', '이번 주', 'Cette semaine', '本周'),
  dashHandedWeek('Done cuts', '完了 cut', '완료 컷', 'Cuts terminés', '完成 cut'),

  // Units of work.
  partTitle('Part {p}', '{p}パート', '{p}파트', 'Partie {p}', '{p}部分'),
  noPart('No part', 'パートなし', '파트 없음', 'Sans partie', '无部分'),
  noClient('No client', '会社なし', '회사 없음', 'Sans client', '无公司'),
  storyboard('Storyboard', '絵コンテ', '콘티', 'Storyboard', '分镜'),

  // Plan signals.
  planOver(
    'Work ends after the deadline',
    '作業の終わりが締切より遅い',
    '실 작업 끝이 마감보다 늦음',
    "Le travail finit après l'échéance",
    '实际完成晚于截止',
  ),
  planHard(
    'Daily share over 1.5× your recent average',
    '1日の割当が最近の平均の1.5倍を超える',
    '하루 할당이 최근 평균의 1.5배를 넘음',
    'Part quotidienne > 1,5× la moyenne récente',
    '每日分配超过近期平均的1.5倍',
  ),
  planLateStart(
    'Start day has passed, not started yet',
    '作業開始日を過ぎたのにまだ未着手',
    '실 작업 시작일이 지났는데 아직 시작 전',
    'Date de début passée, pas encore commencé',
    '已过开始日期但尚未开始',
  ),
  planTight(
    'Daily share above your recent average',
    '1日の割当が最近の平均より多い',
    '하루 할당이 최근 평균보다 많음',
    'Part quotidienne au-dessus de la moyenne récente',
    '每日分配高于近期平均',
  ),

  // Top bar and list.
  sortByDue('By deadline', '締切が近い順', '마감 빠른 순', 'Par échéance', '按截止排序'),
  clear('Clear', '解除', '해제', 'Effacer', '取消'),

  // Filter.
  fAll('All', 'すべて', '전체', 'Tout', '全部'),
  fLate('Overdue', '期限切れ', '지난 것', 'En retard', '已逾期'),
  fWithin3('Within 3 days', '3日以内', '3일 안', 'Sous 3 jours', '3天内'),
  fWithin14('Within 2 weeks', '2週間以内', '2주 안', 'Sous 2 semaines', '2周内'),
  fLater('Later', 'それ以降', '그 뒤', 'Plus tard', '之后'),
  client('Client', '会社', '회사', 'Client', '公司'),
  title('Title', '作品', '작품', 'Titre', '作品'),
  alsoShow('Also show', '一緒に表示', '함께 보기', 'Montrer aussi', '同时显示'),
  alsoDone('Done', '完了したもの', '완료한 것도', 'Terminés', '已完成'),
  alsoDropped('Pulled', '引き上げたもの', '빠진 것도', 'Retirés', '已收回'),
  alsoArchived('Archived', '保管したもの', '보관한 것도', 'Archivés', '已归档'),

  // File menu.
  fileNew('New', '新規', '새로', 'Nouveau', '新建'),
  fileOpen('Open', '開く', '열기', 'Ouvrir', '打开'),
  fileSave('Save', '保存', '저장', 'Enregistrer', '保存'),
  recentFiles('Recent files', '最近のファイル', '최근 파일', 'Fichiers récents', '最近的文件'),
  fileSaveAs('Save as', '名前を付けて保存', '다른 이름으로 저장', 'Enregistrer sous', '另存为'),
  // The same, on the menu's button.
  saveAsShort('Save as', '別名保存', '다른 이름', 'Autre nom', '另存为'),
  fileExport(
    'Export to file',
    'ファイルに書き出す',
    '파일로 내보내기',
    'Exporter vers un fichier',
    '导出为文件',
  ),
  fileImport('Open a file', 'ファイルを開く', '파일 열기', 'Ouvrir un fichier', '打开文件'),
  emptyStart(
    'No work yet',
    'まだ作業がありません',
    '아직 작업이 없어요',
    'Aucun travail pour l’instant',
    '还没有工作',
  ),
  loadSample(
    'Add sample data',
    'サンプルを入れる',
    '예시 데이터 넣기',
    'Ajouter un exemple',
    '加入示例数据',
  ),
  untitled('Untitled', '無題', '무제', 'Sans titre', '未命名'),
  fileMissing(
    'File missing',
    'ファイルがない',
    '파일 없음',
    'Fichier introuvable',
    '文件不存在',
  ),
  saved('Saved', '保存済み', '저장됨', 'Enregistré', '已保存'),
  savedNow('Saved', '保存しました', '저장함', 'Enregistré', '已保存'),
  reconnect('Reconnect', '再接続', '다시 연결', 'Reconnecter', '重新连接'),
  saving('Saving', '保存待ち', '저장 대기', 'À enregistrer', '待保存'),
  notSaved('Not saved', '未保存', '저장 안 됨', 'Non enregistré', '未保存'),

  // A document that would not open, save or read again.
  troubleUnreachable(
    'Can\'t reach the file',
    'ファイルに届きません',
    '파일에 닿을 수 없음',
    'Fichier inaccessible',
    '无法访问文件',
  ),
  troubleEmpty(
    'The file is empty (0 bytes): still downloading, or a save was cut off',
    'ファイルが空です（0 バイト）：ダウンロード中か、保存が途中で切れました',
    '파일이 비어 있음(0바이트) — 저장이 중간에 끊겼거나 아직 내려받는 중',
    'Fichier vide (0 octet) : encore en téléchargement, ou enregistrement interrompu',
    '文件为空（0 字节）：仍在下载，或保存被中断',
  ),
  troubleNotDocument(
    'Not an Anisched document',
    'Anisched の文書ではありません',
    'Anisched 문서가 아님',
    'Pas un document Anisched',
    '不是 Anisched 文档',
  ),
  troubleNewer(
    'Made by a newer Anisched: update the app',
    '新しい Anisched で作られた文書：アプリを更新してください',
    '더 새 Anisched 로 만든 문서: 앱을 업데이트하세요',
    'Créé par un Anisched plus récent : mettez l\'app à jour',
    '由更新版本的 Anisched 创建：请更新应用',
  ),
  troubleDamaged(
    'The file is damaged',
    'ファイルが壊れています',
    '파일이 손상됨',
    'Fichier endommagé',
    '文件已损坏',
  ),
  troubleOther(
    'Something went wrong with the file',
    'ファイルで問題が起きました',
    '파일에 문제가 생겼음',
    'Un problème est survenu avec le fichier',
    '文件出现问题',
  ),
  troubleUnfinished(
    'The save did not finish: trying again',
    '保存が最後まで終わりませんでした：再試行中',
    '저장이 끝까지 안 됨 — 다시 시도 중',
    'L\'enregistrement n\'a pas abouti : nouvel essai',
    '保存未完成：正在重试',
  ),
  troubleRestore(
    'Restore this device\'s last save',
    'この端末の最後の保存から復元',
    '이 기기의 마지막 저장본으로 복구',
    'Restaurer le dernier enregistrement de cet appareil',
    '用此设备上次的保存恢复',
  ),
  troubleNoCopy(
    'No saved copy on this device',
    'この端末に保存コピーがありません',
    '이 기기에 저장본이 없음',
    'Aucune copie enregistrée sur cet appareil',
    '此设备上没有保存副本',
  ),
  docMerged(
    'Changes from another device are in',
    '別の端末の変更を反映しました',
    '다른 기기의 변경을 반영했어요',
    'Les modifications d\'un autre appareil sont intégrées',
    '已合并其他设备的更改',
  ),
  agoText('{v} ago', '{v}前', '{v} 전', 'il y a {v}', '{v}前'),
  justNow('just now', 'たった今', '방금', 'à l\'instant', '刚刚'),
  otherDevices('Also edited on', 'ほかの端末', '다른 기기', 'Aussi modifié sur', '其他设备'),
  docRepaired(
    'Document restored',
    '文書を復元しました',
    '문서를 복구했어요',
    'Document restauré',
    '文档已恢复',
  ),
  troubleDetails('Details', '詳細', '자세히', 'Détails', '详情'),
  troubleCopy('Copy', 'コピー', '복사', 'Copier', '复制'),
  troubleCopied('Copied', 'コピーしました', '복사함', 'Copié', '已复制'),
  troubleRetry('Try again', '再試行', '다시 시도', 'Réessayer', '重试'),

  // Work lanes.
  lanes('Lanes', 'ライン', '라인', 'Lignes', '通道'),
  autoPlace('Auto', '自動配置', '자동 배치', 'Auto', '自动排列'),
  unplannedN(
    'Not planned · {n}',
    'まだ予定にない作業 {n}',
    '아직 예정에 없는 작업 {n}',
    'À planifier · {n}',
    '尚未计划 {n}',
  ),
  placeAll('Place all', 'すべて配置', '모두 놓기', 'Tout placer', '全部放入'),
  placedN('{n} placed', '{n}件を配置しました', '{n}개 놓음', '{n} placés', '已放入 {n} 项'),
  placedOn('Put on {d}', '{d} に置きました', '{d}에 놓음', 'Placé : {d}', '已放到 {d}'),
  workOn('Work on {d}', '{d} の作業', '{d}에 할 작업', 'Travail : {d}', '{d} 的工作'),
  movedTo('Moved to {d}', '{d} に移しました', '{d}로 옮김', 'Déplacé : {d}', '已移到 {d}'),
  movedOver(
    'Overlaps: moved under Over',
    '重なるので「あふれ」に移しました',
    '겹쳐서 넘침으로 감',
    'Chevauchement : mis en excès',
    '有重叠，已移到溢出',
  ),
  placedOver(
    'No free days: put under Over',
    '空きがないので「あふれ」に置きました',
    '빈 날이 없어 넘침에 놓음',
    'Aucun jour libre : mis en excès',
    '没有空档，已放入溢出',
  ),
  overflow('Over', 'あふれ', '넘침', 'Excès', '溢出'),
  addLane('Add a lane', 'ラインを追加', '라인 추가', 'Ajouter une ligne', '添加通道'),
  deleteLane('Delete lane', 'ラインを削除', '라인 삭제', 'Supprimer la ligne', '删除通道'),
  laneN('Lane {n}', 'ライン {n}', '라인 {n}', 'Ligne {n}', '通道 {n}'),

  // Part line and details.
  part('Part', 'パート', '파트', 'Partie', '部分'),
  progress('Progress', '進捗', '진행', 'Avancement', '进度'),
  due('Due', '締切', '마감', 'Échéance', '截止'),
  // The production's dates and the user's own guess at their work: the
  // details' two date pills, the register's per-stage dates and the tabs.
  // One word each for a tab and the dates it shows (유저 2026-11-29):
  // the production schedule, and the user's own plan of work.
  plannedDates('Schedule', 'スケジュール', '스케줄', 'Planning', '日程'),
  myPlan('My plan', '作業予定', '작업 예정', 'Mon plan', '工作计划'),
  // The two chart tabs' names (유저 2026-11-30): 「표」 tells them from
  // the details' rows above.
  slack('Slack', '余裕', '여유', 'Marge', '余量'),
  perDay('Per day', '1日', '하루', 'Par jour', '每天'),
  memo('Memo', 'メモ', '메모', 'Note', '备注'),
  time('Time', '時間', '시간', 'Temps', '时间'),
  usual('Usual', '普段', '평소', 'Habituel', '平时'),
  recent('recent', '最近', '최근', 'récent', '近期'),

  // Settings.
  display('Display', '表示', '화면', 'Affichage', '显示'),
  themeSystem('System', 'システム', '시스템', 'Système', '系统'),
  themeLight('Light', 'ライト', '라이트', 'Clair', '浅色'),
  themeDark('Dark', 'ダーク', '다크', 'Sombre', '深色'),
  language('Language', '言語', '언어', 'Langue', '语言'),
  langDevice('Device', '端末', '기기', 'Appareil', '设备'),
  timerAuto(
    'Start timing when a cut is picked',
    'カットを選ぶとすぐ計測',
    '컷을 고르면 바로 기록 시작',
    'Chronométrer dès qu’un cut est choisi',
    '选中cut即开始计时',
  ),
  restWeekdays(
    'Weekly days off',
    '定休日',
    '쉬는 요일',
    'Repos hebdomadaire',
    '每周休息日',
  ),
  daysOff('Days off', '休み', '쉬는 날', 'Congés', '休息日'),
  viewYears('By year', '年ごと', '해마다', 'Par année', '按年'),
  viewMonths('By month', '月ごと', '달마다', 'Par mois', '按月'),
  viewRunning('In one line', '続けて', '이어서', 'En continu', '连续'),
  holidays('Holidays', '祝日', '공휴일', 'Jours fériés', '节假日'),
  showHolidays(
    'Show holidays',
    '祝日を表示',
    '공휴일 표시',
    'Afficher les jours fériés',
    '显示节假日',
  ),
  restOnHolidays(
    'Rest on holidays',
    '祝日は休む',
    '공휴일에 쉬기',
    'Repos les jours fériés',
    '节假日休息',
  ),
  countryJapan('Japan', '日本', '일본', 'Japon', '日本'),
  countryKorea('Korea', '韓国', '한국', 'Corée', '韩国'),
  countryFrance('France', 'フランス', '프랑스', 'France', '法国'),
  countryChina('China', '中国', '중국', 'Chine', '中国'),
  countryNone('None', 'なし', '없음', 'Aucun', '无'),
  eventTitle('Title', 'タイトル', '제목', 'Titre', '标题'),
  eventTime('Time', '時刻', '시각', 'Heure', '时间'),
  allDay('All day', '終日', '하루 종일', 'Toute la journée', '全天'),
  eventNote('Note', 'メモ', '메모', 'Note', '备注'),
  remove('Remove', '削除', '지우기', 'Supprimer', '删除'),
  add('Add', '追加', '추가', 'Ajouter', '添加'),
  dayStart('Day starts at', '1日の始まり', '하루 시작', 'Début de journée', '一天开始于'),
  dailyGoal('Daily goal', '1日の目標', '하루 목표', 'Objectif du jour', '每日目标'),
  usualPace(
    'Usual pace (cut/day)',
    '普段のペース(1日 cut)',
    '평소 속도 (하루 cut)',
    'Rythme habituel (cut/jour)',
    '平时速度(每天 cut)',
  ),

  // Registration.
  // 「등록할 {x}」 and 「{x} 추가」: one pattern for every kind of work —
  // cuts, or an item stage by its name (유저 2026-11-29: the same words).
  toRegister('{x} to add', '登録する{x}', '등록할 {x}', '{x} à ajouter', '要登记的{x}'),
  addX('Add {x}', '{x}を追加', '{x} 추가', 'Ajouter {x}', '添加{x}'),
  cutNoun('cuts', 'カット', '컷', 'cuts', '镜头'),
  scene('Scene', 'シーン', '신', 'Scène', '场景'),
  // 「지난 달 3」 / 「지난 해 1」: the banded views' folded past, by noun.
  pastN(
    'Past {x} {n}',
    '過去の{x} {n}',
    '지난 {x} {n}',
    'Avant : {x} {n}',
    '过去的{x} {n}',
  ),
  monthNoun('months', '月', '달', 'mois', '月份'),
  yearNoun('years', '年', '해', 'années', '年份'),
  cutName('Cut name', 'カット名', '컷 이름', 'Nom du cut', 'cut 名'),
  episode('Episode', '話数', '화수', 'Épisode', '集数'),
  roles('Roles', '担当', '담당', 'Rôles', '负责'),
  // Settings > stages (유저 2026-12-01): a preset is 「the work's stage
  // list」 (once, as the work is made), a role 「the stages I take on」
  // (each time work is registered).
  presetLists(
    'A work\'s stage list',
    '作品の工程リスト',
    '작품의 공정 목록',
    'Étapes d\'une œuvre',
    '作品的工序列表',
  ),
  myStages('Stages I take on', '担当する工程', '내가 맡는 공정', 'Mes étapes', '我负责的工序'),
  presetBasic('Basic', '基本', '기본', 'Base', '基本'),
  keptDefault(
    'The default cannot be deleted (★ another first)',
    '既定は削除できません（先に別のものを★）',
    '기본은 지울 수 없습니다 (다른 것을 먼저 ★)',
    'Le défaut ne peut pas être supprimé (★ un autre d\'abord)',
    '默认项不能删除（请先给另一个加★）',
  ),
  deleteForGood(
    'Delete (no work yet)',
    '削除（作業なし）',
    '지우기 (작업 없음)',
    'Supprimer (aucun travail)',
    '删除（无工作）',
  ),
  hideStage(
    'Hide (it has work, kept)',
    '非表示（作業は残る）',
    '숨기기 (작업은 남음)',
    'Masquer (le travail reste)',
    '隐藏（保留工作）',
  ),
  stageHidden(
    'It has work, so it is hidden (restore it from the archive)',
    '作業があるので非表示にしました（アーカイブから戻せます）',
    '작업이 있어 숨겼습니다 (보관함에서 되살릴 수 있음)',
    'Elle a du travail : masquée (restaurable depuis les archives)',
    '已有工作，已隐藏（可从归档恢复）',
  ),
  nameTaken(
    'That name is already used, or empty',
    'その名前は使われているか、空です',
    '이미 있는 이름이거나 빈 이름입니다',
    'Nom déjà utilisé ou vide',
    '名称已存在或为空',
  ),
  keptLast(
    'One is always kept',
    '一つは残します',
    '하나는 남겨 둡니다',
    'Il en faut au moins un',
    '至少保留一个',
  ),
  workStages(
    'This work\'s stages',
    'この作品の工程',
    '이 작품의 공정',
    'Étapes de l\'œuvre',
    '本作品的工序',
  ),
  kindCut('By cut', 'カット', '컷', 'Par plan', '按镜头'),
  kindItem('A list of names', '名前のリスト', '이름 목록', 'Liste de noms', '名称列表'),
  forNewWorks('For new works', '新しい作品の既定', '새 작품의 기본', 'Par défaut', '新作品默认'),
  editStageLists(
    'Edit stage lists',
    '工程リストを編集',
    '공정 목록 편집',
    'Modifier les listes',
    '编辑工序列表',
  ),
  stagesN('{n} stages', '工程 {n}', '공정 {n}개', '{n} étapes', '{n} 个工序'),
  reuseAdds(
    'Existing cut: adds {stages}',
    '既存のカットに{stages}を追加',
    '기존 컷에 {stages} 추가',
    'Cut existant : ajoute {stages}',
    '现有镜头：添加{stages}',
  ),
  cutHasStages(
    'Already has these stages',
    'この工程はもうあります',
    '이 공정이 이미 있음',
    'A déjà ces étapes',
    '已有这些工序',
  ),
  // A stretch's length, a unit each (유저 2026-11-30): 2주 2일 · 2w 2d.
  lenYears('{n}y', '{n}年', '{n}년', '{n} an', '{n}年'),
  lenMonths('{n}mo', '{n}か月', '{n}개월', '{n} mois', '{n}个月'),
  lenWeeks('{n}w', '{n}週', '{n}주', '{n} sem', '{n}周'),
  lenDays('{n}d', '{n}日', '{n}일', '{n} j', '{n}天'),
  lenHours('{n}h', '{n}時間', '{n}시간', '{n} h', '{n}小时'),
  lenMinutes('{n}m', '{n}分', '{n}분', '{n} min', '{n}分'),
  skippedN('{n} skipped', '{n}件スキップ', '{n}개 건너뜀', '{n} ignorés', '跳过 {n} 个'),
  stage('Stage', '工程', '공정', 'Étape', '工序'),
  schedule('Schedule', '日程', '일정', 'Calendrier', '日程'),
  takeOut('Remove', '外す', '빼기', 'Retirer', '移除'),
  shared('Shared', '兼用', '겸용', 'Partagé', '兼用'),
  unshare('Unshare', '兼用解除', '겸용 풀기', 'Dissocier', '取消兼用'),
  name('Name', '名前', '이름', 'Nom', '名称'),
  register('Add', '登録', '등록', 'Ajouter', '登记'),
  resetForm('Reset', 'リセット', '초기화', 'Réinitialiser', '重置'),
  inUse('In use', '使用中', '사용 중', 'Utilisé', '使用中'),
  rulerRows('Ruler', '目盛り', '날짜 줄', 'Règle', '标尺'),
  statsSummary('Summary', '概要', '요약', 'Résumé', '概要'),
  statsTable('Table', '明細', '상세 표', 'Tableau', '明细'),
  colRetakes('Retakes', 'リテイク', '리테이크', 'Retakes', '返修'),
  timerRuns(
    '{n} timer runs',
    'タイマー {n}回',
    '타이머 구간 {n}',
    '{n} chronos',
    '计时 {n} 段',
  ),
  retakeRound('Take {n}', 'T{n}', '{n}회차', 'Prise {n}', '第{n}次'),
  rulerYear('Year', '年', '년도', 'Année', '年'),
  rulerMonth('Month', '月', '월', 'Mois', '月'),
  rulerWeekday('Weekday', '曜日', '요일', 'Jour', '星期'),
  more('More', 'その他', '더 보기', 'Plus', '更多'),
  addSpan('Add a stretch', '期間を追加', '구간 추가', 'Ajouter une période', '添加时段'),
  numberClashes(
    '{n} numbers clash',
    '番号の重複 {n}件',
    '번호 겹침 {n}건',
    '{n} numéros en double',
    '编号重复 {n} 项',
  ),
  createNew('Create new', '新規作成', '새로 만들기', 'Créer', '新建'),
  createNamed(
    'Create “{name}”',
    '「{name}」を新規作成',
    '「{name}」 새로 만들기',
    'Créer « {name} »',
    '新建“{name}”',
  ),
  cancel('Cancel', 'キャンセル', '취소', 'Annuler', '取消'),
  colorCustom('Custom colour', 'カスタム色', '직접 고르기', 'Couleur perso', '自定义颜色'),
  colorNone('No colour', '色なし', '색 없음', 'Sans couleur', '无颜色'),
  ok('OK', 'OK', '확인', 'OK', '确定'),

  // Statistics.
  bDay('Day', '日', '일', 'Jour', '日'),
  bWeek('Week', '週', '주', 'Semaine', '周'),
  bMonth('Month', '月', '월', 'Mois', '月'),
  range4w('4 weeks', '4週間', '4주', '4 semaines', '4周'),
  range3m('3 months', '3か月', '3달', '3 mois', '3个月'),
  range12m('12 months', '12か月', '12달', '12 mois', '12个月'),
  kHanded('Done', '完了', '완료', 'Terminés', '完成'),
  kWorked('Work time', '作業時間', '작업 시간', 'Temps de travail', '工作时间'),
  // The work-time card (유저 2026-11-30): time drawn a day.
  wtBars('Bars', '棒グラフ', '막대', 'Barres', '柱状图'),
  wtCalendar('Calendar', 'カレンダー', '달력', 'Calendrier', '日历'),
  wtTotal('Total', '合計', '합계', 'Total', '合计'),
  wtAvg('Daily average', '1日平均', '하루 평균', 'Moyenne par jour', '日均'),
  wtGoal('Goal', '目標', '목표', 'Objectif', '目标'),
  wtNone('No card', 'カードなし', '카드 없음', 'Sans carte', '无卡片'),
  wtLegend('Legend', '凡例', '범례', 'Légende', '图例'),
  bYear('Year', '年', '년', 'Année', '年'),
  kPerCut('Time per cut', 'cut あたり', 'cut 당 시간', 'Temps par cut', '每 cut 用时'),
  kOnTime('On time', '締切遵守', '마감 준수', "À l'heure", '按时率'),
  kFirstDue('vs 1st deadline', '1次締切基準', '1차 마감 기준', '1re échéance', '按第1次截止'),
  kRetake('Retakes', 'リテイク率', '리테이크율', 'Retakes', '返修率'),
  perDayAvg('{v}/day', '1日 {v}', '하루 {v}', '{v}/jour', '每天 {v}'),
  vsPrev('vs prev.', '前期比', '지난 기간', 'vs préc.', '较上期'),
  lateN('{n} late', '遅れ {n}', '지연 {n}', '{n} en retard', '逾期 {n}'),
  extendedN('{n} extended', '延長 {n}', '연장 {n}', '{n} prolongés', '延期 {n}'),
  cHandedCuts('Done cuts', '完了 cut', '완료 cut', 'Cuts terminés', '完成 cut'),
  cAvgLine(
    'dashed = average',
    '点線 = 平均',
    '점선 = 평균',
    'pointillé = moyenne',
    '虚线 = 平均',
  ),
  average('avg {v}', '平均 {v}', '평균 {v}', 'moy. {v}', '平均 {v}'),
  cPace('Pace by stage', '工程別ペース', '공정별 속도', 'Rythme par étape', '各工序速度'),
  cPaceNote(
    'cut/day · grey = all, colour = recent',
    'cut/日 · 灰 = 全期間, 色 = 最近',
    'cut/일 · 회색 = 지금까지, 색 = 최근',
    'cut/jour · gris = tout, couleur = récent',
    'cut/天 · 灰 = 全部, 彩色 = 近期',
  ),
  cWorks(
    'Progress by title',
    '作品別進捗',
    '작품별 진행',
    'Avancement par titre',
    '各作品进度',
  ),
  cWorksNote('done / all', '完了 / 全体', '완료 / 전체', 'terminés / tous', '完成 / 全部'),
  cClients('By client', '会社別', '회사별', 'Par client', '按公司'),
  cClientsNote('done', '完了', '완료', 'terminés', '完成'),
  cLateness('Deadlines kept', '締切遵守', '마감 준수', 'Échéances tenues', '截止遵守'),
  cLatenessNote(
    'when done, against the deadline then',
    '完了時点の締切に対して',
    '완료 때의 마감 기준',
    "à la fin, selon l'échéance d'alors",
    '按完成时的截止',
  ),
  early('Early', '前倒し', '일찍', 'En avance', '提前'),
  onDay('On the day', '当日', '당일', 'Le jour même', '当天'),
  late1('1 day late', '1日遅れ', '1일 늦음', '1 j de retard', '晚1天'),
  late2to3('2–3 days late', '2〜3日遅れ', '2~3일 늦음', '2–3 j de retard', '晚2–3天'),
  late4('4+ days late', '4日以上遅れ', '4일 이상 늦음', '4 j+ de retard', '晚4天以上'),
  noDue('No deadline', '締切なし', '마감 없음', 'Sans échéance', '无截止'),
  cTakes('Takes', 'テイク分布', '테이크 분포', 'Prises', '版本分布'),
  cHeat('When you work', '作業時間帯', '작업 시간대', 'Quand vous travaillez', '工作时段'),
  cHeatNote('weekday × hour', '曜日 × 時間', '요일 × 시간', 'jour × heure', '星期 × 小时'),
  cLanes('Parallel work', '並行作業', '병행 사용', 'Travail en parallèle', '并行工作'),
  cLanesNote(
    'line = worked, faint = planned',
    '線 = 実作業, 薄い = 予定',
    '선 = 실제, 옅은 = 계획',
    'ligne = réel, clair = prévu',
    '线 = 实际, 浅色 = 计划',
  ),
  lanesN('parallel {n}', '並行数 {n}', '병행 수 {n}', 'parallèle {n}', '并行数 {n}'),
  noData(
    'No data in this range',
    'この期間のデータなし',
    '이 기간 기록 없음',
    'Aucune donnée sur cette période',
    '此期间无数据',
  ),

  editTime('Recorded time', '記録時間', '기록한 시간', 'Temps relevé', '记录时间'),
  timeOverlap(
    'Overlaps another stretch',
    '他の記録と重なります',
    '다른 기록과 겹침',
    'Chevauche un autre relevé',
    '与其他记录重叠',
  ),
  timeInvalid(
    'The end must come after the start, and not in the future',
    '終わりは始まりの後、未来でないこと',
    '끝은 시작 뒤, 미래가 아니어야 함',
    'La fin doit suivre le début, sans être future',
    '结束须晚于开始且不在未来',
  ),
  timeStart('Started', '開始', '시작', 'Début', '开始'),
  timeStop('Stopped', '終了', '끝', 'Fin', '结束'),

  charDesign('Char. design', 'キャラデザ', '캐릭터디자인', 'Chara design', '角色设计'),

  // Stage short names (Anicel's `layerProcessAbbrev` / `layerReviseAbbrev`).
  sgConte('SB', 'コンテ', '콘티', 'SB', '分镜'),
  sgLayout('LO', 'LO', 'LO', 'LO', 'LO'),
  sgRoughKey('RK', 'ラフ原', '러프원', 'RK', '粗原'),
  sgKey('KEY', '原画', '원화', 'KEY', '原画'),
  sgInbetween('IB', '動画', '동화', 'IB', '中割'),
  sgFinish('FIN', '仕上', '시아게', 'FIN', '上色'),
  ckDirection('DIR', '演出', '연출', 'DIR', '演出'),
  ckAnimationDirector('AD', '作監', '작감', 'AD', '作监'),
  ckChiefAnimationDirector('CAD', '総作監', '총작감', 'CAD', '总作监'),
  ckDirector('DR', '監督', '감독', 'DR', '导演'),
  ckChiefDirector('CD', '総監督', '총감독', 'CD', '总导演'),
  ckActionAnimationDirector('AAD', 'アク作', '액션', 'AAD', '动作'),
  ckInbetweenCheck('IBC', '動検', '동검', 'IBC', '中检'),
  ckCellCheck('CC', 'セル検', '셀검', 'CC', '赛检'),

  notation('Notation', '表記', '표기', 'Notation', '标记'),
  cutNotation('Cut numbers', 'カット番号', '컷 표기', 'Numéros de cut', 'cut 编号'),
  episodeNotation(
    'Episode numbers',
    '話数',
    '화수 표기',
    "Numéros d'épisode",
    '集数编号',
  ),
  prefixNone('None', 'なし', '없음', 'Aucun', '无'),
  prefixCustom('Your own', '自由入力', '직접 입력', 'Personnalisé', '自定义'),
  digitsN('{n} digits', '{n}桁', '{n}자리', '{n} chiffres', '{n}位'),

  // Date picker headings: what is being picked.
  pickDue('Deadline', '締切日', '마감 날짜', 'Échéance', '截止日期'),
  // When a cut was handed in (유저 2026-12-13: corrected afterwards).
  handedIn('Handed in', '完了日', '완료일', 'Rendu le', '完成日期'),
  pickKickoff('Start date', '着手日', '착수일', 'Date de début', '开工日期'),
  pickPlanStart('Work starts', '作業開始日', '작업 시작일', 'Début du travail', '工作开始日'),
  pickPlanEnd('Work ends', '作業終了日', '작업 종료일', 'Fin du travail', '工作结束日'),
  pickHoldUntil('Expected back', '待ち明け予定', '대기 예상일', 'Retour prévu', '预计恢复'),

  // On hold (waiting on someone else's material).
  hold('On hold', '待ち', '대기', 'En attente', '等待'),
  unhold('Resume', '待ち解除', '대기 해제', 'Reprendre', '解除等待'),
  holdReason('Reason', '理由', '사유', 'Motif', '原因'),
  holdExpected('Expected', '見込み', '예상일', 'Prévu', '预计'),

  onHold('{n} on hold', '待ち {n}', '대기 {n}', '{n} en attente', '等待 {n}'),

  // Taken off the user (work moved to someone else, 引き上げ).
  dropped('Pulled', '引き上げ', '빠짐', 'Retiré', '收回'),
  undoDrop('Undo', '元に戻す', '되돌리기', 'Annuler', '撤销'),

  // Editing a picked bundle (work, episode, part) and adding cuts to it.
  edit('Edit', '編集', '편집', 'Modifier', '编辑'),
  subtitle('Subtitle', 'サブタイトル', '부제', 'Sous-titre', '副标题'),
  editWorkWide(
    'Title and client apply to every episode of the title.',
    '作品名と会社は、その作品の全話に適用されます。',
    '작품 이름과 회사는 그 작품의 모든 화에 적용돼요.',
    'Le titre et le client valent pour tous ses épisodes.',
    '作品名和公司适用于该作品的所有集数。',
  ),
  cutsTaken(
    'Already there: {names}',
    'すでにあります：{names}',
    '이미 있음: {names}',
    'Déjà là : {names}',
    '已存在：{names}',
  ),

  // Undo and redo of the document's writes, and their keys.
  undo('Undo', '元に戻す', '실행 취소', 'Annuler', '撤销'),
  redo('Redo', 'やり直す', '다시 실행', 'Rétablir', '重做'),
  shortcuts('Shortcuts', 'ショートカット', '단축키', 'Raccourcis', '快捷键'),
  pressKeys(
    'Press keys…',
    'キーを押してください…',
    '키를 누르세요…',
    'Appuyez sur des touches…',
    '请按键…',
  ),
  keysDefault('Default', '既定', '기본값', 'Par défaut', '默认'),

  // Put away (보관) and deleted for good (완전 삭제).
  archive('Archive', 'アーカイブ', '보관', 'Archiver', '归档'),
  unarchive('Unarchive', 'アーカイブ解除', '되돌리기', 'Désarchiver', '取消归档'),
  deleteForever('Delete', '完全に削除', '완전 삭제', 'Supprimer', '彻底删除'),
  deleteAsk(
    'Delete for good?',
    '完全に削除しますか？',
    '완전히 삭제할까요?',
    'Supprimer définitivement ?',
    '要彻底删除吗？',
  ),
  deleteCuts('{n} cuts', 'カット {n}', '컷 {n}', '{n} plans', '镜头 {n}'),
  deleteEpisodes('{n} episodes', '話数 {n}', '화 {n}', '{n} épisodes', '集数 {n}'),
  deleteWorks('{n} titles', '作品 {n}', '작품 {n}', '{n} titres', '作品 {n}'),
  deleteTime(
    'Timer time {t} goes too',
    '作業時間 {t} も消えます',
    '작업 시간 {t}도 지워짐',
    'Le temps chronométré {t} aussi',
    '计时 {t} 也会删除',
  ),
  deleteFinal(
    'This cannot be undone.',
    '元に戻せません。',
    '되돌릴 수 없습니다.',
    'Action irréversible.',
    '无法撤销。',
  ),
  restoreBlocked(
    'Cannot unarchive: the same cut and stage is in work again.',
    '戻せません：同じカット・工程の作業がすでにあります。',
    '되돌릴 수 없음: 같은 컷·공정의 작업이 이미 있어요.',
    'Impossible : ce plan et cette étape sont déjà repris.',
    '无法取消归档：相同镜头和工序已有任务。',
  ),

  // Deadline rounds (1st, 2nd … extensions).
  dueRound('Round {n}', '{n}次', '{n}차', '{n}e échéance', '第{n}次'),
  dueRounds('Deadlines', '締切履歴', '마감 차수', 'Échéances', '截止记录');

  const S(this.en, this.ja, this.ko, this.fr, this.zh);

  final String en;
  final String ja;
  final String ko;
  final String fr;
  final String zh;

  /// In the current [appLang].
  String get t => of(appLang.value);

  String of(Lang l) => switch (l) {
    Lang.en => en,
    Lang.ja => ja,
    Lang.ko => ko,
    Lang.fr => fr,
    Lang.zhHans => zh,
  };

  /// [t] with each `{key}` replaced by its value.
  String f(Map<String, Object?> values) {
    var s = t;
    values.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
    return s;
  }
}

/// Short weekday names, Monday first.
List<String> weekdayNames([Lang? lang]) => switch (lang ?? appLang.value) {
  Lang.en => const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
  Lang.ja => const ['月', '火', '水', '木', '金', '土', '日'],
  Lang.ko => const ['월', '화', '수', '목', '금', '토', '일'],
  Lang.fr => const ['lun', 'mar', 'mer', 'jeu', 'ven', 'sam', 'dim'],
  Lang.zhHans => const ['一', '二', '三', '四', '五', '六', '日'],
};

/// The month as a chart header shows it: 「11月」, 「Nov」.
String monthName(int month, [Lang? lang]) {
  final l = lang ?? appLang.value;
  return switch (l) {
    Lang.en => const [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ][month - 1],
    Lang.fr => const [
      'janv',
      'févr',
      'mars',
      'avr',
      'mai',
      'juin',
      'juil',
      'août',
      'sept',
      'oct',
      'nov',
      'déc',
    ][month - 1],
    _ => S.monthLabel.of(l).replaceAll('{m}', '$month'),
  };
}
