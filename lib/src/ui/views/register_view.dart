import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../frame.dart';
import '../../controllers/registration.dart';
import '../../controllers/unit_actions.dart';
import '../../core/size_class.dart';
import '../../services/catalogue_reader.dart';
import '../../models/catalogue.dart';
import '../../models/progress.dart';
import '../../services/catalogue_store.dart';
import '../client_pick.dart';
import '../palette.dart';
import '../cut_add_tools.dart';
import '../date_span.dart';
import '../sliding_row.dart';
import '../fold.dart';
import '../work_stages.dart';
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
    this.reader,
    this.roles = const [],
    this.onCreateClient,
    this.onCreateWork,
    this.onEditPresets,
    this.onCreateEpisode,
    this.onRegister,
    this.preview,
    this.onClientColor,
    this.onWorkColor,
    this.onWrite,
    this.onUndo,
  });

  /// One edit of what the pick lists hold (rename, delete), then the
  /// views reload; null hides the lists' tools.
  final void Function(void Function(CatalogueStore store) write)? onWrite;

  /// The app's undo, offered after a delete in a pick list.
  final VoidCallback? onUndo;

  final DateTime now;
  final ScreenLayout layout;

  /// Searches and the work's cut format; null shows empty lists.
  final CatalogueReader? reader;

  /// Role presets: name and the stages it takes on.
  /// Sets a client's colour (ARGB); null hides the swatch button.
  final void Function(int clientId, int argb)? onClientColor;

  /// Sets a work's own colour, or takes it away (null).
  final void Function(int workId, int? argb)? onWorkColor;

  final List<RoleRow> roles;

  final int Function(String name)? onCreateClient;

  /// A new work, its stages copied from [presetId] (null: the default
  /// preset).
  final int Function(String title, int? clientId, int? presetId)? onCreateWork;

  /// Takes the user to settings, where the presets are edited.
  final VoidCallback? onEditPresets;
  final int Function(int workId, String number)? onCreateEpisode;

  /// Saves the form in one step: the cuts for the cut stages (null when
  /// none) and each item stage's lines; the tasks made and what was
  /// skipped. Null: read-only.
  final Registered Function(
    List<RegistrationDraft> cuts,
    List<ItemDraft> items,
  )?
  onRegister;

  /// What registering would do with each cell ([registrationPreview]):
  /// a new cut, an existing one taking the stages it lacks, or nothing to
  /// add. Null: every cell new.
  final Map<String, CellPlan> Function(
    int episodeId,
    CutDraft cuts,
    List<String> stages,
  )?
  preview;

  @override
  State<RegisterView> createState() => _RegisterViewState();
}

class _RegisterViewState extends State<RegisterView> {
  PickOption<int>? _client;

  /// Colours of the clients the picker has shown (its search answers).
  final _clientColors = <int, int?>{};

  /// Each listed work's own colour.
  final _workColors = <int, int?>{};

  /// A work's own colour; null when it has none (it then goes by its
  /// client's — the picker shows an empty square).
  Color? _workColor(int id) => ownColor(_workColors[id]);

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

  /// What the pick lists last showed, for their tools: whether each item
  /// is used, an episode's subtitle (kept when renumbered), a part's id.
  final _used = <(CatalogueKind, int), bool>{};
  final _clientsUsed = <int, bool>{};
  final _episodeTitles = <int, String?>{};
  final _partIds = <String, ({int id, bool used})>{};

  /// The tools for one kind of list: rename and delete through
  /// [RegisterView.onWrite]; a picked item renamed shows its new name, a
  /// picked one deleted is unpicked.
  PresetTools<T>? _tools<T>({
    required bool Function(T value) inUse,
    required void Function(CatalogueStore s, T value, String name) rename,
    required void Function(CatalogueStore s, T value) delete,
    required void Function(T value, String? name) after,
    Color? Function(T value)? colorOf,
    void Function(T value, Color color)? recolor,
    void Function(T value)? uncolor,
    bool Function(T value)? editable,
    List<Widget> Function(T value)? extras,
  }) {
    final write = widget.onWrite;
    if (write == null) return null;
    return PresetTools<T>(
      inUse: inUse,
      rename: (v, name) {
        write((s) => rename(s, v, name));
        setState(() => after(v, name));
      },
      delete: (v) {
        write((s) => delete(s, v));
        setState(() => after(v, null));
      },
      colorOf: colorOf,
      recolor: recolor,
      uncolor: uncolor,
      editable: editable,
      extras: extras,
      onUndo: widget.onUndo,
    );
  }

  /// While dragging across the grid: true picks, false drops.
  bool? _paint;
  final _scrollKey = GlobalKey();

  /// The stages that can be checked (유저 2026-12-01): the picked work's
  /// own, in its order, then the roles' others; with no work picked yet,
  /// the roles' alone.
  List<String> get _allStages => {
    if (_work != null) ..._workStages,
    for (final r in widget.roles) ...r.stages,
  }.toList();

  /// The picked work's stage names, in order ([_readWork]).
  List<String> _workStages = const [];

  void _refold() => setState(() {});

  @override
  void initState() {
    super.initState();
    Folds.newCuts.addListener(_refold);
    unawaited(_readPresets());
    if (widget.roles.isNotEmpty) _stages.addAll(widget.roles.first.stages);
  }

  @override
  void didUpdateWidget(RegisterView old) {
    super.didUpdateWidget(old);
    if (_stages.isEmpty && old.roles.isEmpty && widget.roles.isNotEmpty) {
      _stages.addAll(widget.roles.first.stages);
    }
    // The document was read again: a stage's kind may have changed.
    if (!identical(old.roles, widget.roles)) {
      unawaited(_readWork());
      unawaited(_readPresets());
    }
  }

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
    final f = (await widget.reader?.numberStyles())?.cut;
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
    final p = await widget.reader?.presets();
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
    final r = widget.reader;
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
    final p = widget.preview;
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
      widget.onRegister != null &&
      _work != null &&
      _episode != null &&
      (_cutsReady(plan) || _itemDrafts().isNotEmpty);

  /// Registers what can be: a cell with nothing to add is skipped (the
  /// data's rule), said after in the note with the count.
  void _register() {
    final cb = widget.onRegister;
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
      ..addAll(widget.roles.isEmpty ? const [] : widget.roles.first.stages);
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

  /// The checked stages, in order.
  List<String> get _checked => [
    for (final s in _allStages)
      if (_stages.contains(s)) s,
  ];

  /// A deadline day's end.
  static DateTime? _endOf(DateTime? d) => d == null ? null : endOfDay(d);

  /// [stage]'s dates: its own, else the stage above's — copied down, so
  /// LO's dates start 原画's until 原画 gets its own.
  ({DateTime kickoff, DateTime? due, bool ownKickoff, bool ownDue}) _datesOf(
    String stage,
  ) {
    var kickoff = _kickoff;
    DateTime? due;
    for (final s in _checked) {
      final own = _ownDates[s];
      kickoff = own?.kickoff ?? kickoff;
      due = own?.due ?? due;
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
      final own = _ownDates[stage];
      _ownDates[stage] = due
          ? (kickoff: own?.kickoff, due: d)
          : (kickoff: d, due: own?.due);
    });
  }

  // ---- build ----

  /// The cut list keeps side margins: room to drag the page without
  /// starting a pick on a block (every screen alike, 유저 2026-11-29).
  EdgeInsets get _listPadding => const EdgeInsets.symmetric(horizontal: 22);

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return ColoredBox(
      color: c.panel,
      child: Column(
        children: [
          Expanded(
            child: PillArea(
              child: Listener(
                onPointerUp: (_) {
                  if (_paint != null) setState(() => _paint = null);
                },
                onPointerCancel: (_) {
                  if (_paint != null) setState(() => _paint = null);
                },
                child: OwnScroll(
                  builder: (controller) => Scrollbar(
                    controller: controller,
                    child: SingleChildScrollView(
                      key: _scrollKey,
                      controller: controller,
                      physics: _paint == null
                          ? null
                          : const NeverScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        12,
                        12,
                        12,
                        20 + PillArea.room(context),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 10,
                        children: [
                          _section(
                            key: 'reg-sec-work',
                            icon: Icons.movie_outlined,
                            title: S.title.t,
                            child: _workPicks(context),
                          ),
                          _section(
                            key: 'reg-sec-roles',
                            icon: Icons.badge_outlined,
                            title: S.roles.t,
                            child: _roleRows(context),
                          ),
                          _section(
                            key: 'reg-sec-dates',
                            icon: Icons.event_outlined,
                            title: S.schedule.t,
                            // Each card the register makes (one per stage)
                            // with its own production dates; the names as
                            // wide as the longest of them.
                            child: LayoutBuilder(
                              builder: (context, box) {
                                final name = nameColumnWidth(
                                  widestText(context, [
                                    for (final s in _checked) stageText(s),
                                  ], _stageName),
                                  box.maxWidth,
                                );
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 4,
                                  children: [
                                    for (final s in _checked)
                                      _stageDates(s, name),
                                  ],
                                );
                              },
                            ),
                          ),
                          // What to register, by the checked stages' kind
                          // (유저 2026-11-29): the cut grid for cut stages,
                          // then each item stage's list of names.
                          if (_cutStages.isNotEmpty)
                            _section(
                              key: 'reg-sec-cuts',
                              icon: Icons.view_module_outlined,
                              title: S.toRegister.f({'x': S.cutNoun.t}),
                              trailing: _sceneSwitch(context),
                              child: _cutList(context),
                            ),
                          for (final st in _itemStages)
                            _section(
                              key: 'reg-sec-items-$st',
                              icon: Icons.list_alt,
                              title: S.toRegister.f({'x': stageText(st)}),
                              child: ItemLines(
                                key: Key('item-lines-$st'),
                                id: st,
                                lines: _linesOf(st),
                                onChanged: () => setState(() {}),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          _actions(context),
        ],
      ),
    );
  }

  /// The section head's scene switch (유저 2026-11-29): the work counts
  /// its cuts by scene or not, saved with the work; an icon, lit when on.
  Widget? _sceneSwitch(BuildContext context) {
    final w = _work;
    final write = widget.onWrite;
    if (w == null || widget.reader == null) return null;
    return Align(
      alignment: Alignment.centerRight,
      child: IconButton(
        key: const Key('scene-switch'),
        tooltip: S.scene.t,
        isSelected: _scenes,
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.movie_filter_outlined, size: 18),
        selectedIcon: const Icon(Icons.movie_filter, size: 18),
        onPressed: write == null
            ? null
            : () {
                final on = !_scenes;
                write((s) => s.setWorkUsesScenes(w.value, on));
                setState(() => _setScenes(on));
              },
      ),
    );
  }

  /// One card of the form: its icon and title on the left (any tools on
  /// the right), then its contents.
  Widget _section({
    required String key,
    required IconData icon,
    required String title,
    required Widget child,
    Widget? trailing,
  }) {
    final c = AppColors.of(context);
    return Panel(
      key: Key(key),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            spacing: 6,
            children: [
              Icon(icon, size: 16, color: c.muted),
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: c.muted,
                ),
              ),
              if (trailing != null) Expanded(child: trailing),
            ],
          ),
          child,
        ],
      ),
    );
  }

  Widget _workPicks(BuildContext context) {
    final r = widget.reader;
    // The pickers at their own widths, wrapping; never wider than half a
    // row, so a narrow screen still holds two a row (회사 | 작품, 화 |
    // 파트), the words fitted (유저 2026-11-28/29).
    return LayoutBuilder(
      builder: (context, box) {
        final half = ((box.maxWidth - 10) / 2).floorToDouble();
        final fw = half < 200 ? half : 200.0;
        final sw = half < 130 ? half : 130.0;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            ClientPick(
              picked: _client,
              reader: r,
              colors: _clientColors,
              width: fw,
              onPicked: (x) => setState(() {
                _client = x;
                _work = null;
                _episode = null;
                _part = null;
              }),
              onCreate: widget.onCreateClient,
              inUse: _clientsUsed,
              tools: _tools<int>(
                inUse: (id) => _clientsUsed[id] ?? true,
                rename: (s, id, name) => s.renameClient(id, name),
                delete: (s, id) => s.deleteClient(id),
                after: (id, name) {
                  if (_client?.value != id) return;
                  if (name == null) {
                    _client = _work = _episode = null;
                    _part = null;
                  } else {
                    _client = (value: id, title: name, note: null);
                  }
                },
                colorOf: (id) => clientColorOf(id, _clientColors[id]),
                recolor: widget.onClientColor == null
                    ? null
                    : (id, col) {
                        _clientColors[id] = col.toARGB32();
                        widget.onClientColor!(id, col.toARGB32());
                        setState(() {});
                      },
              ),
              onColor: widget.onClientColor == null
                  ? null
                  : (id, argb) {
                      widget.onClientColor!(id, argb);
                      setState(() {});
                    },
            ),
            PickField<int>(
              key: const Key('pick-work'),
              current: _work?.value,
              createWith: _presetChip(),
              label: S.title.t,
              width: fw,
              value: _work?.title,
              search: (q) async {
                if (r == null) return const [];
                final rows = await r.searchWorks(q, clientId: _client?.value);
                for (final x in rows) {
                  _used[(CatalogueKind.work, x.id)] = x.inUse;
                  _workColors[x.id] = x.color;
                }
                return [
                  for (final x in rows)
                    (value: x.id, title: x.title, note: null),
                ];
              },
              onPicked: _pickWork,
              tools: _tools<int>(
                inUse: (id) => _used[(CatalogueKind.work, id)] ?? true,
                rename: (s, id, name) => s.renameWork(id, name),
                // ⚙: the work's own stage list (유저 2026-12-01).
                extras: switch ((r, widget.onWrite)) {
                  (final reader?, final write?) => (id) => [
                    IconButton(
                      key: Key('work-settings-$id'),
                      tooltip: S.workStages.t,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 32,
                        height: 32,
                      ),
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.settings_outlined, size: 18),
                      onPressed: () => unawaited(
                        showWorkStages(
                          context,
                          workId: id,
                          title: S.workStages.t,
                          reader: reader,
                          write: (body) {
                            write(body);
                            if (_work?.value == id) unawaited(_readWork());
                          },
                        ),
                      ),
                    ),
                  ],
                  _ => null,
                },
                delete: (s, id) => s.deleteWork(id),
                after: (id, name) {
                  if (_work?.value != id) return;
                  if (name == null) {
                    _work = _episode = null;
                    _part = null;
                  } else {
                    _work = (value: id, title: name, note: null);
                  }
                },
                // A work's own colour (유저 2026-11-30), or none: it then
                // shows its client's.
                colorOf: _workColor,
                recolor: widget.onWorkColor == null
                    ? null
                    : (id, col) {
                        _workColors[id] = col.toARGB32();
                        widget.onWorkColor!(id, col.toARGB32());
                        setState(() {});
                      },
                uncolor: widget.onWorkColor == null
                    ? null
                    : (id) {
                        _workColors[id] = null;
                        widget.onWorkColor!(id, null);
                        setState(() {});
                      },
              ),
              onCreate: widget.onCreateWork == null
                  ? null
                  : (name) async => (
                      value: widget.onCreateWork!(
                        name,
                        _client?.value,
                        _preset,
                      ),
                      title: name,
                      note: null,
                    ),
            ),
            PickField<int>(
              key: const Key('pick-episode'),
              current: _episode?.value,
              label: S.episode.t,
              width: sw,
              enabled: _work != null,
              value: _episode?.title,
              search: (q) async {
                final w = _work;
                if (r == null || w == null) return const [];
                final rows = await r.searchEpisodes(w.value, q);
                for (final x in rows) {
                  _used[(CatalogueKind.episode, x.id)] = x.inUse;
                  _episodeTitles[x.id] = x.title;
                }
                return [
                  for (final x in rows)
                    (value: x.id, title: x.number, note: x.title),
                ];
              },
              onPicked: _pickEpisode,
              tools: _tools<int>(
                inUse: (id) => _used[(CatalogueKind.episode, id)] ?? true,
                // The number changes; the subtitle stays.
                rename: (s, id, name) =>
                    s.renameEpisode(id, name, title: _episodeTitles[id]),
                delete: (s, id) => s.deleteEpisode(id),
                after: (id, name) {
                  if (_episode?.value != id) return;
                  if (name == null) {
                    _episode = null;
                    _part = null;
                  } else {
                    _episode = (
                      value: id,
                      title: episodeShown(name),
                      note: null,
                    );
                  }
                },
              ),
              onCreate: widget.onCreateEpisode == null
                  ? null
                  : (name) async {
                      final id = widget.onCreateEpisode!(_work!.value, name);
                      return (value: id, title: episodeShown(name), note: null);
                    },
            ),
            PickField<String>(
              key: const Key('pick-part'),
              current: _part,
              label: S.part.t,
              width: sw,
              enabled: _episode != null,
              value: _part,
              search: (q) async {
                if (r == null) return const [];
                final e = _episode;
                final rows = e == null
                    ? const <PartRow>[]
                    : await r.parts(e.value);
                for (final x in rows) {
                  _partIds[x.label] = (id: x.id, used: x.inUse);
                }
                return [
                  (value: '', title: '—', note: null),
                  for (final x in rows)
                    if (x.label.contains(q))
                      (value: x.label, title: x.label, note: '${x.cutCount}'),
                ];
              },
              tools: _tools<String>(
                // 「—」 (no part) and a typed new one are not saved parts.
                editable: _partIds.containsKey,
                inUse: (label) => _partIds[label]?.used ?? true,
                rename: (s, label, name) =>
                    s.renamePart(_partIds[label]!.id, name),
                delete: (s, label) => s.deletePart(_partIds[label]!.id),
                after: (label, name) {
                  if (_part == label) _part = name;
                },
              ),
              onPicked: (x) =>
                  setState(() => _part = x.value.isEmpty ? null : x.value),
              onCreate: (name) async => (value: name, title: name, note: null),
            ),
          ],
        );
      },
    );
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
          for (final role in widget.roles)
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
      for (final r in widget.roles)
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
  /// or a drag across (inside its own list), renamed by a long press.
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
      child: GestureDetector(
        onLongPress: pair == null
            ? () {
                setState(() {
                  _pickBlock = b;
                  _picked.clear();
                });
                unawaited(_rename(id));
              }
            : null,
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
      ),
    );
  }

  /// The screen's foot, fixed above the tabs (and the keyboard): 「초기화」
  /// on the left, quiet; 「등록」 on the right, the main action.
  Widget _actions(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      key: const Key('register-actions'),
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // The quiet one gives way first on a narrow screen.
            Flexible(
              child: TextButton.icon(
                key: const Key('register-reset'),
                onPressed: widget.onRegister == null ? null : _reset,
                style: TextButton.styleFrom(foregroundColor: c.muted),
                icon: const Icon(Icons.restart_alt, size: 18),
                label: Text(
                  S.resetForm.t,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            FilledButton(
              key: const Key('register'),
              onPressed: _readyWith(_plan()) ? _register : null,
              child: Text(S.register.t),
            ),
          ],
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
    final can = widget.onRegister != null;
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
