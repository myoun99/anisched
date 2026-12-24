import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../form_parts.dart';
import '../../controllers/registration.dart';
import '../../core/size_class.dart';
import '../../services/catalogue_reader.dart';
import '../../models/catalogue.dart';
import '../../models/progress.dart' show PartGroup;
import '../client_pick.dart';
import '../catalogue_lists.dart';
import '../plan_actions.dart';
import '../cut_add_tools.dart';
import '../date_span.dart';
import '../sliding_row.dart';
import '../fold.dart';
import '../instant.dart';
import '../item_lines.dart';
import '../../models/stage_names.dart';
import '../fit_text.dart';
import '../format.dart';
import '../due_button.dart';
import '../pick_field.dart';
import '../theme.dart';
import '../widgets.dart';
import '../text/strings.dart';
import '../notice.dart';

/// Registering cuts in four cards (유저 2026-11-28): [회사 · 작품 · 화 ·
/// 파트] — each picks from what is registered, with 「+ 새로 만들기」 at
/// the bottom of its list; [담당] — roles (several at once: their stages
/// together) and one checkbox per stage; [일정] — each stage's dates; and
/// [등록할 컷] — the list of cut blocks that will be saved, filled by the
/// tools above it (「범위로 추가」: first cut to last; 「직접 추가」: one
/// by name). Picked blocks (tap or drag across) can be paired as shared
/// (one block, two cuts), renamed or deleted.
class RegisterView extends StatefulWidget {
  const RegisterView({
    super.key,
    required this.now,
    required this.layout,
    required this.act,
    this.onEditPresets,
  });

  final DateTime now;
  final ScreenLayout layout;

  /// What it reads and does; read only without a document to write.
  final PlanActions act;

  /// Takes the user to settings, where the presets are edited.
  final VoidCallback? onEditPresets;

  @override
  State<RegisterView> createState() => _RegisterViewState();
}

class _RegisterViewState extends State<RegisterView> {
  PickOption<int>? _client;

  late final _lists = CatalogueLists(_act, changed: () => setState(() {}));

  PlanActions get _act => widget.act;
  CatalogueReader? get _reader => _act.data.reader;

  /// Role presets: a name and the stages it takes on.
  List<RoleRow> get _roles => _act.data.roles;
  bool get _writable => _act.data.writable;

  PickOption<int>? _work;
  PickOption<int>? _episode;
  String? _part;
  final _stages = <String>{};

  /// The cuts to register: one draft, or one a scene (S1, S2 …) for a
  /// work counted by scene ([_scenes]).
  List<CutDraft> _blocks = [CutDraft(count: 0)];

  /// The work counts its cuts by scene: a block a scene.
  bool _scenes = false;

  /// The block the picked cells are in (picking in another starts over).
  int _pickBlock = 0;

  CutDraft get _cuts => _blocks[_pickBlock];

  /// Each item stage's lines as typed, by stage name.
  final _items = <String, List<ItemLine>>{};

  final _picked = <String>{};

  /// The first stage's start until set: the day of registering.
  late final DateTime _kickoff = DateTime(
    widget.now.year,
    widget.now.month,
    widget.now.day,
  );

  /// Dates set on one stage's row, by stage name; a stage without its own
  /// takes the stage above's (the first: [_kickoff], no deadline).
  final _ownDates = <String, ({DateTime? kickoff, DateTime? due})>{};

  /// While dragging across the grid: true picks, false drops.
  bool? _paint;
  final _scrollKey = GlobalKey();

  /// The stages that can be checked (유저 2026-12-01): the picked work's
  /// own, in its order, then the roles' others; with no work picked yet,
  /// the roles' alone.
  List<String> get _allStages => {
    if (_work != null) ..._workStages,
    for (final r in _roles) ...r.stages,
  }.toList();

  /// The picked work's stage names, in order ([_readWork]).
  List<String> _workStages = const [];

  void _refold() => setState(() {});

  @override
  void initState() {
    super.initState();
    _was = _roles;
    Folds.newCuts.addListener(_refold);
    unawaited(_readPresets());
    if (_roles.isNotEmpty) _stages.addAll(_roles.first.stages);
  }

  @override
  void didUpdateWidget(RegisterView old) {
    super.didUpdateWidget(old);
    if (_stages.isEmpty && _was.isEmpty && _roles.isNotEmpty) {
      _stages.addAll(_roles.first.stages);
    }
    // The document was read again: a stage's kind may have changed.
    if (!identical(_was, _roles)) {
      unawaited(_readWork());
      unawaited(_readPresets());
    }
    _was = _roles;
  }

  /// The roles as last built with.
  List<RoleRow> _was = const [];

  @override
  void dispose() {
    Folds.newCuts.removeListener(_refold);
    super.dispose();
  }

  // ---- steps ----

  Future<void> _pickWork(PickOption<int> w) async {
    setState(() {
      _work = w;
      _episode = null;
      _part = null;
      _kinds = const {};
      _workStages = const [];
    });
    await _readWork(scenes: true);
    if (!mounted) return;
    final f = (await _reader?.numberStyles())?.cut;
    if (!mounted || f == null) return;
    setState(() => _rebuildCuts(prefix: f.prefix, width: f.digits));
  }

  void _pickEpisode(PickOption<int> e) => setState(() {
    _episode = e;
    _part = null;
  });

  /// [old] again, its cells kept, in another notation or scene.
  static CutDraft _redraft(
    CutDraft old, {
    String? prefix,
    int? width,
    String? scene,
    bool keepScene = true,
  }) =>
      CutDraft(
          count: 0,
          prefix: prefix ?? old.prefix,
          width: width ?? old.width,
          scene: keepScene ? old.scene : scene,
        )
        ..extras.addAll(old.extras)
        ..renames.addAll(old.renames)
        ..removed.addAll(old.removed)
        ..shared.addAll(old.shared);

  /// The lists in the work's notation, their cells kept.
  void _rebuildCuts({String? prefix, int? width}) {
    _blocks = [
      for (final b in _blocks) _redraft(b, prefix: prefix, width: width),
    ];
    _picked.clear();
  }

  /// Scenes on: the cuts so far become S1, more scenes added below; off:
  /// the first block alone, without its scene.
  void _setScenes(bool on) {
    if (on == _scenes) return;
    _scenes = on;
    _blocks = on
        ? [_redraft(_blocks.first, scene: 'S1', keepScene: false)]
        : [_redraft(_blocks.first, scene: null, keepScene: false)];
    _pickBlock = 0;
    _picked.clear();
  }

  /// 「신 추가」: the next scene, empty, in the same notation.
  void _addScene() => setState(() {
    final f = _blocks.first;
    _blocks = [
      ..._blocks,
      CutDraft(
        count: 0,
        prefix: f.prefix,
        width: f.width,
        scene: 'S${_blocks.length + 1}',
      ),
    ];
  });

  /// A scene's block taken away (the others keep their names).
  void _dropScene(int b) => setState(() {
    _blocks = [..._blocks]..removeAt(b);
    _pickBlock = 0;
    _picked.clear();
  });

  // ---- grid picking ----

  String? _cellAt(Offset global) {
    final box = _scrollKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return null;
    final result = BoxHitTestResult();
    box.hitTest(result, position: box.globalToLocal(global));
    for (final e in result.path) {
      final t = e.target;
      if (t is RenderMetaData && t.metaData is String) {
        return t.metaData as String;
      }
    }
    return null;
  }

  void _paintAt(Offset global, {bool start = false}) {
    final at = _cellAt(global);
    if (at == null) return;
    // 「<block>|<cell>」: picking stays inside one block (a scene's).
    final bar = at.indexOf('|');
    final b = int.parse(at.substring(0, bar));
    final n = at.substring(bar + 1);
    if (b != _pickBlock) {
      if (!start) return;
      _picked.clear();
      _pickBlock = b;
    }
    setState(() {
      final has = _picked.contains(n);
      if (start) _paint = !has;
      if (_paint == null || _paint == has) return;
      _paint! ? _picked.add(n) : _picked.remove(n);
    });
  }

  Future<void> _rename(String id) async {
    // The value alone in the field (12, 12A); the notation outside it.
    final name = await askName(
      context,
      title: S.cutName.t,
      initial: _cuts.valueOf(id),
      prefix: _cuts.prefix,
    );
    if (name == null || !mounted) return;
    setState(() {
      _cuts.rename(id, name);
      _picked.clear();
    });
  }

  // ---- saving ----

  /// The checked stages, in order.
  List<String> get _stageList => [
    for (final s in _allStages)
      if (_stages.contains(s)) s,
  ];

  /// The picked work's stage kinds by stage name ([_readWork]); a stage
  /// it has not got yet goes by its name.
  Map<String, StageKind> _kinds = const {};

  StageKind _kindOf(String stage) => _kinds[stage] ?? defaultStageKind(stage);

  /// The stage presets, for a new work's stage list; the one picked for
  /// the next new work (null: the default).
  List<PresetRow> _presets = const [];
  int? _preset;

  /// The preset menu's last line (settings), as its value.
  static const _editPresets = -1;

  Future<void> _readPresets() async {
    final p = await _reader?.presets();
    if (!mounted || p == null) return;
    setState(() {
      _presets = p;
      if (!p.any((x) => x.id == _preset)) _preset = null;
    });
  }

  /// Beside 「새로 만들기」 in the work list: which stage list the new
  /// work takes — only when there is more than one to take (유저
  /// 2026-12-01: one preset, the screen as before). Making and editing
  /// them is settings' ([onEditPresets]).
  Widget? _presetChip() {
    if (_presets.length < 2) return null;
    return StatefulBuilder(
      builder: (context, setLocal) {
        final on =
            _presets.where((p) => p.id == _preset).firstOrNull ??
            _presets.firstWhere(
              (p) => p.isDefault,
              orElse: () => _presets.first,
            );
        return AppMenu<int?>(
          key: const Key('new-work-preset'),
          tooltip: S.presetLists.t,
          onSelected: (id) {
            if (id == _editPresets) {
              // The work list closes; settings opens.
              Navigator.of(context).pop();
              widget.onEditPresets?.call();
              return;
            }
            setState(() => _preset = id);
            setLocal(() {});
          },
          itemBuilder: (_) => [
            for (final p in _presets)
              CheckedPopupMenuItem<int?>(
                key: Key('new-work-preset-${p.id}'),
                value: p.id,
                checked: p.id == on.id,
                child: Text(
                  '${presetText(p.name, p.seedKey)}  ${p.stages.length}',
                ),
              ),
            if (widget.onEditPresets != null)
              PopupMenuItem<int?>(
                key: const Key('new-work-preset-edit'),
                value: _editPresets,
                child: Row(
                  spacing: 8,
                  children: [
                    const Icon(Icons.settings_outlined, size: 18),
                    Text(S.editStageLists.t),
                  ],
                ),
              ),
          ],
          child: ToolbarButton(
            label: presetText(on.name, on.seedKey),
            selected: true,
            dropdown: true,
          ),
        );
      },
    );
  }

  /// Reads the picked work's stage kinds — and, just picked ([scenes]),
  /// whether it counts its cuts by scene.
  Future<void> _readWork({bool scenes = false}) async {
    final w = _work?.value;
    final r = _reader;
    if (w == null || r == null) return;
    final (uses, stages, kinds) = await (
      r.workUsesScenes(w),
      r.stages(w),
      r.stageKinds(w),
    ).wait;
    if (!mounted || _work?.value != w) return;
    setState(() {
      if (scenes) _setScenes(uses);
      _kinds = {for (final st in stages) st.name: ?kinds[st.id]};
      _workStages = [for (final st in stages) st.name];
    });
  }

  /// The checked stages that take cuts.
  List<String> get _cutStages => [
    for (final s in _stageList)
      if (_kindOf(s) == StageKind.cut) s,
  ];

  /// The checked stages that take named items.
  List<String> get _itemStages => [
    for (final s in _stageList)
      if (_kindOf(s) == StageKind.item) s,
  ];

  /// [stage]'s lines; 콘티 starts with one, named for itself (an episode's
  /// storyboard, split further by name when need be).
  List<ItemLine> _linesOf(String stage) => _items.putIfAbsent(
    stage,
    () => [if (stage == StageWork.conte.korean) ItemLine(stageText(stage))],
  );

  /// The item drafts the form would register: one per item stage with a
  /// named line.
  List<ItemDraft> _itemDrafts() => [
    for (final s in _itemStages)
      if ([for (final l in _linesOf(s)) ?l.entry] case final entries
          when entries.isNotEmpty)
        ItemDraft(
          workId: _work!.value,
          episodeId: _episode!.value,
          stage: s,
          items: entries,
          kickoffAt: _datesOf(s).kickoff,
          dueAt: _endOf(_datesOf(s).due),
        ),
  ];

  /// What registering does with each cell (the data's rule: an existing
  /// cut takes the stages it lacks; only one that has them all, or a
  /// name twice on the grid, clashes). Empty before an episode is picked.
  List<Map<String, CellPlan>> _plan() {
    final e = _episode;
    final p = _act.when(_act.preview);
    final stages = _cutStages;
    final none = e == null || p == null || stages.isEmpty;
    return [
      for (final b in _blocks)
        if (none) const <String, CellPlan>{} else p(e.value, b, stages),
    ];
  }

  /// A block with cuts to register, not all skipped.
  static bool _blockReady(CutDraft b, Map<String, CellPlan> plan) =>
      b.total > 0 && (plan.isEmpty || plan.values.any((p) => p is! CellClash));

  /// Cuts to register for the cut stages: some, and not all skipped.
  bool _cutsReady(List<Map<String, CellPlan>> plan) =>
      _cutStages.isNotEmpty &&
      [for (final (i, b) in _blocks.indexed) _blockReady(b, plan[i])]
          .any((x) => x);

  bool _readyWith(List<Map<String, CellPlan>> plan) =>
      _writable &&
      _work != null &&
      _episode != null &&
      (_cutsReady(plan) || _itemDrafts().isNotEmpty);

  /// Registers what can be: a cell with nothing to add is skipped (the
  /// data's rule), said after in the note with the count.
  void _register() {
    final cb = _act.when(_act.registerAll);
    final plan = _plan();
    if (cb == null || !_readyWith(plan)) return;
    final cutStages = _cutStages;
    final items = _itemDrafts();
    // A draft a block with cuts to register (a scene's, or the one).
    final ready = [
      for (final (i, b) in _blocks.indexed)
        if (cutStages.isNotEmpty && _blockReady(b, plan[i])) (b, plan[i]),
    ];
    final done = cb([
      for (final (b, _) in ready)
        RegistrationDraft(
          workId: _work!.value,
          episodeId: _episode!.value,
          partLabel: _part,
          stages: cutStages,
          cuts: b,
          kickoffAt: _kickoff,
          schedules: {
            for (final s in cutStages)
              s: (
                kickoffAt: _datesOf(s).kickoff,
                dueAt: _endOf(_datesOf(s).due),
              ),
          },
        ),
    ], items);
    final skipped = done.skipped.length;
    final withCuts = ready.isNotEmpty;
    var cutCount = 0;
    for (final (b, p) in ready) {
      cutCount += b.total - p.values.whereType<CellClash>().length;
    }
    // Saved: the form starts over, as when the screen first opened.
    setState(_clear);
    _snack(
      [
        S.register.t,
        if (withCuts) '$cutCount cut',
        for (final d in items) '${stageText(d.stage)} ${d.items.length}',
        if (skipped > 0) S.skippedN.f({'n': skipped}),
      ].join(' · '),
      key: 'registered-snack',
    );
  }

  /// Everything typed and picked, to put back after a reset.
  ({
    PickOption<int>? client,
    PickOption<int>? work,
    PickOption<int>? episode,
    String? part,
    Set<String> stages,
    List<CutDraft> cuts,
    bool scenes,
    Map<String, List<ItemLine>> items,
    Map<String, ({DateTime? kickoff, DateTime? due})> dates,
  })
  _snapshot() => (
    client: _client,
    work: _work,
    episode: _episode,
    part: _part,
    stages: {..._stages},
    cuts: _blocks,
    scenes: _scenes,
    items: {
      for (final MapEntry(key: k, value: v) in _items.entries)
        k: [for (final l in v) l.copy()],
    },
    dates: {..._ownDates},
  );

  /// The form as the screen first opens it: nothing picked, the first
  /// role's stages, no cuts yet, starting today.
  void _clear() {
    _client = null;
    _work = null;
    _episode = null;
    _part = null;
    _stages
      ..clear()
      ..addAll(_roles.isEmpty ? const [] : _roles.first.stages);
    final f = _blocks.first;
    _blocks = [CutDraft(count: 0, prefix: f.prefix, width: f.width)];
    _scenes = false;
    _pickBlock = 0;
    _ownDates.clear();
    _items.clear();
    _picked.clear();
  }

  /// 「초기화」: the form empties at once; the snack bar's undo puts back
  /// what was there (no confirmation first).
  void _reset() {
    final was = _snapshot();
    setState(_clear);
    _snack(
      S.resetForm.t,
      key: 'reset-snack',
      undo: () {
        setState(() {
          _client = was.client;
          _work = was.work;
          _episode = was.episode;
          _part = was.part;
          _stages
            ..clear()
            ..addAll(was.stages);
          _blocks = was.cuts;
          _scenes = was.scenes;
          _pickBlock = 0;
          _items
            ..clear()
            ..addAll(was.items);
          _ownDates
            ..clear()
            ..addAll(was.dates);
        });
      },
    );
  }

  void _snack(String text, {required String key, VoidCallback? undo}) =>
      showNotice(
        context,
        text,
        key: Key(key),
        action: undo == null
            ? null
            : (
                label: S.undoDrop.t,
                onPressed: undo,
                key: const Key('reset-undo'),
              ),
      );

  /// A deadline day's end.
  static DateTime? _endOf(DateTime? d) => d == null ? null : endOfDay(d);

  /// [stage]'s dates: its own, else the stage above's — copied down, so
  /// LO's dates start 原画's until 原画 gets its own.
  ({DateTime kickoff, DateTime? due, bool ownKickoff, bool ownDue}) _datesOf(
    String stage,
  ) {
    var kickoff = _kickoff;
    DateTime? due;
    for (final s in _stageList) {
      final own = _ownDates[s];
      kickoff = own?.kickoff ?? kickoff;
      due = own?.due ?? due;
      // Never a deadline before the start: the stage's own date stands,
      // the one copied from above meets it.
      if (due != null && due.isBefore(kickoff)) {
        own?.kickoff == null ? kickoff = due : due = kickoff;
      }
      if (s == stage) {
        return (
          kickoff: kickoff,
          due: due,
          ownKickoff: own?.kickoff != null,
          ownDue: own?.due != null,
        );
      }
    }
    return (kickoff: kickoff, due: due, ownKickoff: false, ownDue: false);
  }

  Future<void> _pickDate(String stage, {required bool due}) async {
    final now = _datesOf(stage);
    final d = await pickDay(
      context,
      title: due ? S.pickDue.t : S.pickKickoff.t,
      value: due ? now.due : now.kickoff,
      near: due ? now.kickoff : now.due,
      today: widget.now,
    );
    if (d == null || !mounted) return;
    setState(() {
      // The date just picked stands; the other moves to it if they cross.
      var (from, to) = (_ownDates[stage]?.kickoff, _ownDates[stage]?.due);
      if (due) {
        to = d;
        if (from != null && d.isBefore(from)) from = d;
      } else {
        from = d;
        if (to != null && to.isBefore(d)) to = d;
      }
      _ownDates[stage] = (kickoff: from, due: to);
    });
  }

  // ---- build ----

  /// The cut list keeps side margins: room to drag the page without
  /// starting a pick on a block (every screen alike, 유저 2026-11-29).
  EdgeInsets get _listPadding => const EdgeInsets.symmetric(horizontal: 22);

  @override
  Widget build(BuildContext context) => Listener(
    onPointerUp: (_) {
      if (_paint != null) setState(() => _paint = null);
    },
    onPointerCancel: (_) {
      if (_paint != null) setState(() => _paint = null);
    },
    child: FormScreen(
      scrollKey: _scrollKey,
      physics: _paint == null ? null : const NeverScrollableScrollPhysics(),
      foot: _foot(),
      sections: [
        TitledPanel(
          key: const Key('reg-sec-work'),
          icon: Icons.movie_outlined,
          title: S.title.t,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [?_recent(), _workPicks(context)],
            ),
          ],
        ),
        TitledPanel(
          key: const Key('reg-sec-roles'),
          icon: Icons.badge_outlined,
          title: S.roles.t,
          children: [_roleRows(context)],
        ),
        TitledPanel(
          key: const Key('reg-sec-dates'),
          icon: Icons.event_outlined,
          title: S.schedule.t,
          // Each card the register makes (one per stage) with its own
          // production dates; the names as wide as the longest of them.
          children: [
            LayoutBuilder(
              builder: (context, box) {
                final name = nameColumnWidth(
                  widestText(context, [
                    for (final s in _stageList) stageText(s),
                  ], _stageName),
                  box.maxWidth,
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [for (final s in _stageList) _stageDates(s, name)],
                );
              },
            ),
          ],
        ),
        // What to register, by the checked stages' kind (유저 2026-11-29):
        // the cut grid for cut stages, then each item stage's list of
        // names.
        if (_cutStages.isNotEmpty)
          TitledPanel(
            key: const Key('reg-sec-cuts'),
            icon: Icons.view_module_outlined,
            title: S.toRegister.f({'x': S.cutNoun.t}),
            trailing: _sceneSwitch(context),
            children: [_cutList(context)],
          ),
        for (final st in _itemStages)
          TitledPanel(
            key: Key('reg-sec-items-$st'),
            icon: Icons.list_alt,
            title: S.toRegister.f({'x': stageText(st)}),
            children: [
              ItemLines(
                key: Key('item-lines-$st'),
                id: st,
                lines: _linesOf(st),
                onChanged: () => setState(() {}),
              ),
            ],
          ),
      ],
    ),
  );

  /// The titles last worked on, newest first: a press fills in where that
  /// work is (its episode, part and stage), so the next part is a few
  /// numbers away.
  Widget? _recent() {
    final last = <int, PartGroup>{};
    int newest(PartGroup g) => g.tasks.fold(0, (n, t) => t.id > n ? t.id : n);
    for (final g in _act.data.groups) {
      final was = last[g.workId];
      if (was == null || newest(g) > newest(was)) last[g.workId] = g;
    }
    if (last.isEmpty) return null;
    final cards = last.values.toList()
      ..sort((a, b) => newest(b).compareTo(newest(a)));
    return SlidingRow(
      key: const Key('recent-works'),
      children: [
        for (final g in cards.take(8))
          ChoicePill(
            key: Key('recent-work-${g.workId}'),
            label: '${g.workTitle} ${g.episodeNumber}',
            selected:
                _work?.value == g.workId && _episode?.value == g.episodeId,
            onTap: () => unawaited(_like(g)),
          ),
      ],
    );
  }

  /// The form filled in as [g] was registered; its cuts and dates are new.
  Future<void> _like(PartGroup g) async {
    final client = _act.data.clientOf(g);
    setState(
      () => _client = client == null
          ? null
          : (value: client.id, title: client.name, note: null),
    );
    await _pickWork((value: g.workId, title: g.workTitle, note: null));
    if (!mounted || _work?.value != g.workId) return;
    setState(() {
      _episode = (value: g.episodeId, title: g.episodeNumber, note: null);
      _part = g.partId == null ? null : g.partLabel;
      _stages
        ..clear()
        ..add(g.stageName);
    });
  }

  Widget _foot() {
    final plan = _plan();
    final ready = _readyWith(plan);
    return FormFoot(
      sum: ready ? _sum() : _missing(),
      onDone: ready ? _register : null,
      onReset: _writable ? _reset : null,
    );
  }

  /// What the button would make.
  String _sum() {
    final cuts = _cutStages.isEmpty
        ? 0
        : _blocks.fold(0, (n, b) => n + b.total);
    final last = [for (final s in _stageList) ?_datesOf(s).due]
        .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    return [
      '${_work!.title} ${_episode!.title}',
      _stageList.map(stageText).join(', '),
      if (cuts > 0) '$cuts cut',
      if (last != null) '~${last.month}/${last.day}',
    ].join(' · ');
  }

  /// The first thing still to choose.
  String _missing() => S.chooseX.f({
    'x': _work == null
        ? S.title.t
        : _episode == null
        ? S.episode.t
        : _stageList.isEmpty
        ? S.roles.t
        : _cutStages.isNotEmpty
        ? S.cutNoun.t
        : stageText(_stageList.first),
  });

  /// The section head's scene switch (유저 2026-11-29): the work counts
  /// its cuts by scene or not, saved with the work; an icon, lit when on.
  Widget? _sceneSwitch(BuildContext context) {
    final w = _work;
    if (w == null || _reader == null) return null;
    return Align(
      alignment: Alignment.centerRight,
      child: IconButton(
        key: const Key('scene-switch'),
        tooltip: S.scene.t,
        isSelected: _scenes,
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.movie_filter_outlined, size: 18),
        selectedIcon: const Icon(Icons.movie_filter, size: 18),
        onPressed: !_writable
            ? null
            : () {
                final on = !_scenes;
                _act.setUsesScenes(w.value, on);
                setState(() => _setScenes(on));
              },
      ),
    );
  }

  Widget _workPicks(BuildContext context) {
    // The pickers at their own widths, wrapping; never wider than half a
    // row, so a narrow screen still holds two a row (회사 | 작품, 화 |
    // 파트), the words fitted (유저 2026-11-28/29).
    return LayoutBuilder(
      builder: (context, box) {
        final half = ((box.maxWidth - 10) / 2).floorToDouble();
        final fw = half < 200 ? half : 200.0;
        final sw = half < 130 ? half : 130.0;
        final works = _lists.works(
          context,
          of: _client?.value,
          after: _workChanged,
          staged: (id) {
            if (_work?.value == id) unawaited(_readWork());
          },
        );
        final episodes = switch (_work) {
          final w? => _lists.episodes(w.value, after: _episodeChanged),
          null => null,
        };
        final parts = switch (_episode) {
          final e? => _lists.parts(
            e.value,
            none: true,
            after: (label, name) {
              if (_part == label) _part = name;
            },
          ),
          null => null,
        };
        Future<List<PickOption<T>>> none<T>(String _) async => const [];
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            ClientPick(
              picked: _client,
              lists: _lists,
              width: fw,
              onPicked: (x) => setState(() {
                _client = x;
                _work = null;
                _episode = null;
                _part = null;
              }),
              onChanged: _clientChanged,
            ),
            PickField<int>(
              key: const Key('pick-work'),
              current: _work?.value,
              createWith: _presetChip(),
              label: S.title.t,
              width: fw,
              value: _work?.title,
              search: works.search,
              tools: works.tools,
              onPicked: _pickWork,
              onCreate: _act.when(
                (String name) async => (
                  value: _act.createWork(name, _client?.value, _preset),
                  title: name,
                  note: null,
                ),
              ),
            ),
            PickField<int>(
              key: const Key('pick-episode'),
              current: _episode?.value,
              label: S.episode.t,
              width: sw,
              enabled: _work != null,
              value: _episode?.title,
              search: episodes?.search ?? none,
              tools: episodes?.tools,
              onPicked: _pickEpisode,
              onCreate: _act.when(
                (String name) async => (
                  value: _act.createEpisode(_work!.value, name),
                  title: episodeShown(name),
                  note: null,
                ),
              ),
            ),
            PickField<String>(
              key: const Key('pick-part'),
              current: _part,
              label: S.part.t,
              width: sw,
              enabled: _episode != null,
              value: _part,
              search: parts?.search ?? none,
              tools: parts?.tools,
              onPicked: (x) =>
                  setState(() => _part = x.value.isEmpty ? null : x.value),
              onCreate: (name) async => (value: name, title: name, note: null),
            ),
          ],
        );
      },
    );
  }

  // What is picked, renamed or deleted (null) in a list.

  void _clientChanged(int id, String? name) {
    if (_client?.value != id) return;
    if (name == null) {
      _client = _work = _episode = null;
      _part = null;
    } else {
      _client = (value: id, title: name, note: null);
    }
  }

  void _workChanged(int id, String? name) {
    if (_work?.value != id) return;
    if (name == null) {
      _work = _episode = null;
      _part = null;
    } else {
      _work = (value: id, title: name, note: null);
    }
  }

  void _episodeChanged(int id, String? name) {
    if (_episode?.value != id) return;
    _episode = name == null ? null : (value: id, title: name, note: null);
    if (name == null) _part = null;
  }

  /// Roles first (several may be on: their stages together), then each
  /// stage's own checkbox; folded, only the checked stages show.
  Widget _roleRows(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 6,
    children: [
      // One row the finger slides along: most people use one or two.
      SlidingRow(
        key: const Key('roles-row'),
        children: [
          for (final role in _roles)
            ToolbarButton(
              key: Key('role-${role.name}'),
              label: roleText(role),
              selected: _roleOn(role.stages),
              onTap: () => setState(() => _toggleRole(role.stages)),
            ),
        ],
      ),
      ValueListenableBuilder<bool>(
        valueListenable: Folds.registerStages,
        builder: (context, open, _) => Wrap(
          spacing: 14,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FoldToggle(
              key: const Key('fold-stages'),
              state: Folds.registerStages,
              label: S.stagesN.f({'n': _stages.length}),
            ),
            for (final s in _allStages)
              if (open || _stages.contains(s)) _stageBox(s),
          ],
        ),
      ),
    ],
  );

  /// A role is on when all its stages are checked.
  bool _roleOn(List<String> stages) =>
      stages.isNotEmpty && stages.every(_stages.contains);

  /// Turns a role on (adds its stages) or off (drops those no other role
  /// that stays on also takes).
  void _toggleRole(List<String> stages) {
    if (!_roleOn(stages)) {
      _stages.addAll(stages);
      return;
    }
    final kept = {
      for (final r in _roles)
        if (!identical(r.stages, stages) && _roleOn(r.stages)) ...r.stages,
    };
    _stages.removeWhere((s) => stages.contains(s) && !kept.contains(s));
  }

  Widget _stageBox(String s) => InkWell(
    key: Key('stage-$s'),
    onTap: () => setState(
      () => _stages.contains(s) ? _stages.remove(s) : _stages.add(s),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Checkbox(
          value: _stages.contains(s),
          visualDensity: VisualDensity.compact,
          onChanged: (v) =>
              setState(() => v == true ? _stages.add(s) : _stages.remove(s)),
        ),
        Text(stageText(s), style: const TextStyle(fontSize: 13)),
      ],
    ),
  );

  /// The picked blocks' tools, by the blocks (the fold's row, right end):
  /// shared, name, delete, unpick — icons, faint with nothing picked.
  Widget _pickTools(BuildContext context) {
    final picked = [
      for (final x in _cuts.cells)
        if (_picked.contains(x)) x,
    ];
    final any = picked.isNotEmpty;
    VoidCallback act(void Function() f) =>
        () => setState(() {
          f();
          _picked.clear();
        });
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 6,
      runSpacing: 6,
      children: [
        ToolbarButton(
          key: const Key('cut-share'),
          enabled: _cuts.canShare(picked),
          label: S.shared.t,
          icon: Icons.link,
          selected: false,
          onTap: _cuts.canShare(picked)
              ? act(() => _cuts.toggleShared(picked))
              : null,
        ),
        ToolbarButton(
          key: const Key('cut-rename'),
          enabled: picked.length == 1,
          label: S.name.t,
          icon: Icons.drive_file_rename_outline,
          selected: false,
          onTap: picked.length == 1 ? () => _rename(picked.single) : null,
        ),
        ToolbarButton(
          key: const Key('cut-delete'),
          enabled: any,
          label: S.remove.t,
          icon: Icons.delete_outline,
          selected: false,
          onTap: any ? act(() => _cuts.delete(picked)) : null,
        ),
        ToolbarButton(
          key: const Key('cut-clear'),
          enabled: any,
          label: S.clear.t,
          icon: Icons.close,
          selected: false,
          onTap: any ? () => setState(_picked.clear) : null,
        ),
      ],
    );
  }

  /// The tools that fill the list (first cut ~ last cut and 「범위로
  /// 추가」, 「직접 추가」), the count, then the list itself: one block a
  /// cut, a shared pair one block. A work counted by scene has a list a
  /// scene (S1, S2 … each from cut 1), and 「신 추가」 under them.
  Widget _cutList(BuildContext context) {
    final c = AppColors.of(context);
    final plan = _plan();
    final total = _blocks.fold(0, (n, b) => n + b.total);
    Widget blocks(int b) => Padding(
      padding: _listPadding,
      child: Wrap(
        key: Key(_scenes ? 'cut-blocks-${_blocks[b].scene}' : 'cut-blocks'),
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final id in _blocks[b].cells)
            // A shared pair is one block, on its first cell.
            if (!_blocks[b].shared.containsValue(id))
              _block(context, b, id, plan[b]),
        ],
      ),
    );
    Widget scene(int b) {
      final d = _blocks[b];
      return Column(
        key: Key('scene-${d.scene}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            spacing: 8,
            children: [
              Text(
                d.scene!,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text('${d.total} cut', style: TextStyle(color: c.muted)),
              const Spacer(),
              if (_blocks.length > 1)
                IconButton(
                  key: Key('scene-drop-${d.scene}'),
                  tooltip: S.remove.t,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.close, size: 16, color: c.faint),
                  onPressed: () => _dropScene(b),
                ),
            ],
          ),
          CutAddTools(draft: d, first: 1, onChanged: () => setState(() {})),
          if (Folds.newCuts.value) blocks(b),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (!_scenes)
          CutAddTools(
            draft: _blocks.first,
            first: 1,
            onChanged: () => setState(() {}),
          ),
        Row(
          spacing: 8,
          children: [
            FoldToggle(
              key: const Key('fold-new-cuts'),
              state: Folds.newCuts,
              label: '$total cut',
            ),
            Text('× ${_cutStages.length}', style: TextStyle(color: c.muted)),
            Expanded(child: _pickTools(context)),
          ],
        ),
        if (!_scenes && Folds.newCuts.value) blocks(0),
        if (_scenes) ...[
          for (var b = 0; b < _blocks.length; b++) ...[
            if (b > 0) Divider(height: 1, color: c.line),
            scene(b),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('scene-add'),
              onPressed: _addScene,
              icon: const Icon(Icons.add, size: 18),
              label: Text(S.addX.f({'x': S.scene.t})),
            ),
          ),
        ],
      ],
    );
  }

  /// One block: a cut, or a shared pair (「C012/C013」); picked by a tap
  /// or a drag across (inside its own list).
  Widget _block(
    BuildContext context,
    int b,
    String id,
    Map<String, CellPlan> plan,
  ) {
    final d = _blocks[b];
    final pair = d.shared[id];
    final ids = [id, ?pair];
    final on = b == _pickBlock && ids.every(_picked.contains);
    return MetaData(
      metaData: '$b|$id',
      behavior: HitTestBehavior.opaque,
      child: Listener(
        onPointerDown: (e) {
          if (e.kind == PointerDeviceKind.mouse &&
              e.buttons != kPrimaryMouseButton) {
            return;
          }
          _paintAt(e.position, start: true);
        },
        onPointerMove: (e) {
          if (_paint != null) _paintAt(e.position);
        },
        child: PlannedCutBlock(
          key: Key(_scenes ? 'cell-${d.scene}-$id' : 'cell-$id'),
          label: ids.map(d.shown).join('/'),
          plans: [for (final i in ids) plan[i]],
          picked: on,
        ),
      ),
    );
  }

  static const _stageName = TextStyle(fontWeight: FontWeight.w700);

  /// One stage's row: its name, then 「제작」 [start → deadline]; a date
  /// copied from the stage above shows faint until set here.
  Widget _stageDates(String stage, double nameWidth) {
    final c = AppColors.of(context);
    final d = _datesOf(stage);
    final can = _writable;
    Widget date(String key, DateTime? day, bool own, bool due) => InkWell(
      key: Key('$key-$stage'),
      onTap: can ? () => _pickDate(stage, due: due) : null,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Text(
          day == null ? '—' : formatDate(day),
          style: TextStyle(
            color: own ? null : c.muted,
            decoration: can ? TextDecoration.underline : null,
            decorationColor: c.faint,
          ),
        ),
      ),
    );
    return Row(
      key: Key('reg-stage-dates-$stage'),
      spacing: 10,
      children: [
        SizedBox(
          width: nameWidth,
          child: FitText(stageText(stage), style: _stageName),
        ),
        Flexible(
          child: DateSpanPill(
            label: S.plannedDates.t,
            start: date('reg-kickoff', d.kickoff, d.ownKickoff, false),
            end: date('reg-due', d.due, d.ownDue, true),
          ),
        ),
      ],
    );
  }
}
