import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide UndoHistory;
import 'package:flutter/services.dart';

import '../controllers/catalogue_controller.dart';
import '../controllers/timer_cut.dart';
import '../controllers/unit_actions.dart';
import '../core/clock.dart';
import '../core/size_class.dart';
import '../models/progress.dart';
import '../services/catalogue_reader.dart';
import '../services/catalogue_store.dart';
import '../services/device_settings.dart';
import '../services/document_session.dart';
import '../services/work_timer.dart';
import 'document_menu.dart';
import 'empty_start.dart';
import 'other_devices.dart';
import 'due_button.dart';
import 'selection_bar.dart';
import 'theme.dart';
import 'undo.dart';
import 'view_window.dart';
import 'views/chart.dart';
import 'views/dashboard_view.dart';
import 'views/register_view.dart';
import 'views/settings_view.dart';
import 'views/sheet_view.dart';
import 'views/stats_view.dart';
import 'views/work_time_card.dart';
import 'views/timeline_view.dart';
import 'views/unplanned_strip.dart';
import 'views/work_view.dart';
import 'text/strings.dart';
import 'notice.dart';
import 'plan_actions.dart';
import 'timer_pill.dart';
import 'frame.dart';
import 'main_menu.dart';
import 'card_panel.dart';
import 'part_line.dart';

/// The app's screens. Five have a tab ([tabs]); the list is the schedule
/// tab's other shape, the settings open from the menu.
enum AppView {
  dashboard(S.today, Icons.check_circle_outline),
  list(S.plannedDates, Icons.view_list_outlined),
  timeline(S.plannedDates, Icons.view_timeline_outlined),
  work(S.myPlan, Icons.event_note_outlined),
  register(S.viewRegister, Icons.add),
  stats(S.viewStats, Icons.bar_chart_rounded),
  settings(S.viewSettings, Icons.settings_outlined);

  const AppView(this.word, this.icon);

  final S word;
  final IconData icon;

  String get label => word.t;

  /// The tabs, in their order.
  static const tabs = [dashboard, timeline, register, work, stats];

  /// The tab a screen stands under; null: none (the settings).
  AppView? get tab => switch (this) {
    list => timeline,
    settings => null,
    final v => v,
  };

  /// A chart of days: the head names its month and goes to today.
  bool get isChart => this == timeline || this == work;

  /// What of it the 「보기」 window changes; null: nothing.
  Viewed? get viewed => switch (this) {
    timeline || list => Viewed.schedule,
    work => Viewed.work,
    stats => Viewed.stats,
    dashboard || register || settings => null,
  };
}

/// The app: [AppFrame] with the screens in it, its head and tabs, the
/// opened card, and the timer's pill.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    this.initialView = AppView.list,
    this.reader,
    this.store,
    this.timer,
    this.clock = systemClock,
    this.session,
    this.picker = const PlatformPicker(),
    this.remote,
    this.deviceId,
    this.onSample,
  });

  /// Fills an empty document with example work (the web preview's first
  /// run); null offers only 등록.
  final void Function(CatalogueStore store, DateTime now)? onSample;

  final AppView initialView;

  /// Reads the user's catalogue off the main isolate; null shows empty
  /// views.
  final CatalogueReader? reader;

  /// Writes on the main isolate (status changes); null keeps the app
  /// read-only.
  final CatalogueStore? store;

  /// The work timer's store (writes on the main isolate).
  final WorkTimerStore? timer;

  /// Source of "now" for deadlines; injectable for tests.
  final Clock clock;

  /// The document this app edits (autosave, open, save as); null hides
  /// the file menu.
  final DocumentSessionBase? session;
  final DocumentPicker picker;

  /// The last resume check, for the save-state icon.
  final ValueListenable<RemoteCheck?>? remote;

  /// This device's id in the document's devices list: the others are
  /// shown beside the document's name ([OtherDevices]); null: none.
  final String? deviceId;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late AppView _view = widget.initialView;

  /// What the screens show and change, the time bar's cut, and what the
  /// user can do.
  late final _data = CatalogueController(
    reader: widget.reader,
    store: widget.store,
    clock: widget.clock,
  );
  late final _cut = TimerCut(_data, widget.timer);
  late final _do = PlanActions(data: _data, context: context);

  StreamSubscription<DocumentChange>? _doc;

  @override
  void initState() {
    super.initState();
    _data.addListener(_changed);
    _cut.addListener(_changed);
    _data.opened.addListener(_changed);
    _doc = widget.session?.changes.listen(_onDocument);
    widget.remote?.addListener(_onRemote);
    unawaited(_data.load());
  }

  @override
  void didUpdateWidget(AppShell old) {
    super.didUpdateWidget(old);
    _data
      ..reader = widget.reader
      ..store = widget.store
      ..clock = widget.clock;
    _cut.timer = widget.timer;
  }

  @override
  void dispose() {
    _reveal.dispose();
    _toDaysOff.dispose();
    unawaited(_doc?.cancel());
    widget.remote?.removeListener(_onRemote);
    _cut.dispose();
    _data.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  void _onDocument(DocumentChange change) {
    if (!mounted) return;
    switch (change) {
      case DocumentChange.content:
        _data.reload();
      case DocumentChange.merged:
        // Another device's changes are in (유저 2026-12-02): one short
        // line; a newer one takes its place (showNotice), never a pile.
        showNotice(
          context,
          S.docMerged.t,
          key: const Key('doc-merged'),
          icon: Icons.sync,
        );
      case DocumentChange.state:
        setState(() {});
    }
  }

  /// The file came back to life from this device's last save: say so.
  void _onRemote() {
    if (!mounted || widget.remote?.value is! RemoteRepaired) return;
    showNotice(
      context,
      S.docRepaired.t,
      key: const Key('doc-repaired'),
      icon: Icons.settings_backup_restore,
    );
  }

  /// The file menu's keys ([DocumentMenu]): new, open, save, save as.
  /// In a browser 저장 is the export, as the menu says.
  Map<String, VoidCallback>? _fileKeys(BuildContext context) {
    final menu = _file;
    if (menu == null) return null;
    void run(Future<void> Function(BuildContext) job) =>
        unawaited(job(context));
    return {
      ShortcutAction.fileNew: () => run(menu.newDocument),
      ShortcutAction.fileOpen: () => run(menu.open),
      ShortcutAction.fileSave: () => run(menu.save),
      ShortcutAction.fileSaveAs: () => run(menu.saveAs),
    };
  }

  /// The schedule tab's shape, bars or the list, as last left.
  late AppView _schedule = _view == AppView.list
      ? AppView.list
      : AppView.timeline;

  /// The tab the settings go back to.
  late AppView _tab = _view.tab == null ? AppView.dashboard : _view;

  void _select(AppView v) {
    if (v == _view) return;
    setState(() {
      _view = v;
      if (v.tab != null) _tab = v;
      if (v.tab == AppView.timeline) _schedule = v;
    });
  }

  /// A tab pressed: the schedule in the shape it was left in.
  void _onTab(int i) {
    final v = AppView.tabs[i];
    _select(v == AppView.timeline ? _schedule : v);
  }

  /// The settings, at the days off (the menu's 「쉬는 날」).
  final _toDaysOff = ValueNotifier<int>(0);

  DocumentMenu? get _file => switch (widget.session) {
    final s? => DocumentMenu(session: s, picker: widget.picker),
    null => null,
  };

  void _openMenu() => unawaited(
    showMainMenu(
      context,
      file: _file,
      places: [
        (
          key: 'pick',
          icon: Icons.checklist,
          word: S.pickSeveral.t,
          go: () {
            _select(_schedule);
            _data.selection.start();
          },
        ),
        (
          key: 'days-off',
          icon: Icons.event_busy_outlined,
          word: S.daysOff.t,
          go: () {
            _select(AppView.settings);
            _toDaysOff.value++;
          },
        ),
        (
          key: 'archive',
          icon: Icons.archive_outlined,
          word: S.archiveBox.t,
          go: () {
            _data.filter = _data.filter.copyWith(showArchived: true);
            _select(AppView.list);
          },
        ),
        (
          key: 'settings',
          icon: Icons.settings_outlined,
          word: S.viewSettings.t,
          go: () => _select(AppView.settings),
        ),
      ],
    ),
  );

  Widget _head(ScreenLayout layout) {
    final settings = _view == AppView.settings;
    return AppHead(
      lead: settings
          ? HeadButton(
              key: const Key('head-back'),
              icon: Icons.arrow_back,
              word: S.back.t,
              onTap: () => _select(_tab),
            )
          : HeadButton(
              key: const Key('file-menu'),
              icon: Icons.menu,
              word: S.menu.t,
              onTap: _openMenu,
            ),
      title: switch (_view) {
        _ when _view.isChart => ChartMonth(
          now: widget.clock(),
          size: layout.size,
          word: _view.label,
        ),
        AppView.dashboard => HeadTitle(
          MaterialLocalizations.of(context)
              .formatMediumDate(widget.clock().toLocal()),
        ),
        _ => HeadTitle(_view.label),
      },
      tools: [
        if (_data.history case final h?)
          UndoButtons(history: h, onUndo: _do.undo, onRedo: _do.redo),
        if ((widget.reader, widget.deviceId) case (final r?, final id?))
          OtherDevices(
            reader: r,
            self: id,
            now: widget.clock,
            refresh: _data.refresh,
          ),
        if (_file case final f?) SaveButton(menu: f, remote: widget.remote),
        if (_view.isChart) TodayButton(now: widget.clock()),
        if (_view.viewed case final of?)
          HeadButton(
            key: const Key('view-button'),
            icon: Icons.tune,
            word: S.view.t,
            onTap: () => unawaited(
              showViewWindow(
                context,
                of: of,
                data: _data,
                act: _do,
                size: layout.size,
                asList: () => _view == AppView.list,
                onShape: (list) =>
                    _select(list ? AppView.list : AppView.timeline),
              ),
            ),
          ),
      ],
    );
  }

  /// The card opened on a chart, in the frame's place for it.
  Widget? _card(DateTime now, {required bool beside}) {
    if (!_view.isChart) return null;
    final open = _data.opened;
    final g = _data.visible(now).where((g) => g.key == open.value).firstOrNull;
    if (g == null) return null;
    return CardPanel(
      group: g,
      now: now,
      wiring: _wiring(),
      beside: beside,
      onClose: open.close,
    );
  }

  /// One wiring for every view that opens a card's details.
  UnitWiring _wiring() =>
      _do.wiring(onPickCut: widget.timer == null ? null : _cut.pick);

  /// A unit for the list to open and bring into sight.
  final _reveal = ValueNotifier<String?>(null);

  /// The dashboard's 「go to the card」: the list, that card open.
  void _openCard(PartGroup g) {
    _select(AppView.list);
    _reveal.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal.value = g.key);
  }

  /// [v] with the filters on over it and, on the work chart, the units
  /// not planned yet under it; the pill floats between.
  Widget _screen(AppView v, ScreenLayout layout, DateTime now) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (v.viewed case final of?) FilterChips(of: of, data: _data, act: _do),
      Expanded(child: PillArea(child: _viewFor(v, layout))),
      if (v == AppView.work)
        UnplannedStrip(
          groups: _data.unplanned(now),
          now: now,
          onPlace: _do.when((g) => _place([g.key], layout)),
          onPlaceAll: _do.when(
            () => _place([
              for (final g in _data.unplanned(widget.clock())) g.key,
            ], layout),
          ),
          onUnfold: _data.opened.value == null || layout.landscape
              ? null
              : _data.opened.close,
        ),
    ],
  );

  /// Cards of the strip pressed: planned, the first brought into sight.
  void _place(List<String> keys, ScreenLayout layout) {
    final p = _do.placeInPlan(keys);
    if (p == null) return;
    chartView.value = chartView.value.bringing(
      p.start,
      p.end,
      now: widget.clock(),
      size: layout.size,
    );
  }

  Widget _viewFor(AppView v, ScreenLayout layout) {
    const plans = {
      AppView.dashboard,
      AppView.list,
      AppView.timeline,
      AppView.work,
    };
    if (_data.loaded && _data.works.isEmpty && plans.contains(v)) {
      final sample = widget.onSample;
      return EmptyStart(
        onRegister: () => _select(AppView.register),
        onSample: sample == null ? null : _do.when(() => _do.fill(sample)),
      );
    }
    final now = widget.clock();
    final shown = _data.visible(now);
    final wiring = _wiring();
    return switch (v) {
      AppView.dashboard => DashboardView(
        now: now,
        layout: layout,
        reader: widget.reader,
        visible: _view == AppView.dashboard,
        refresh: _data.refresh,
        clientOf: _do.clientOf,
        onOpen: _openCard,
        onWorked: () {
          workTimeDay.value = now;
          _select(AppView.stats);
        },
      ),
      AppView.list => SheetView(
        parts: shown,
        now: now,
        layout: layout,
        wiring: wiring,
        onReorder: _do.when(_do.reorder),
        reveal: _reveal,
      ),
      AppView.timeline => TimelineView(
        open: _data.opened,
        parts: shown,
        onReorder: _do.when(_do.reorder),
        onDue: _do.when(_do.setDue),
        now: now,
        layout: layout,
        days: _data.days,
        selection: _data.selection,
        onSchedule: _do.when(_do.schedule),
        events: _data.events,
        cardEvents: _data.cardEvents,
        onNewEvent: _do.when(_do.newEvent),
        onEvent: _do.when(_do.editEvent),
        onRulerPress: _do.when(_do.newRulerEvent),
      ),
      AppView.work => WorkView(
        open: _data.opened,
        lanes: _data.lanes,
        wiring: wiring,
        // The same filter as the list's and the schedule chart's.
        parts: {for (final g in shown) g.key: g},
        now: now,
        layout: layout,
        days: _data.days,
        onRulerPress: _do.when(_do.newRulerEvent),
        onRulerEvent: _do.when(_do.editEvent),
        onMove: _do.when(_do.moveBar),
        onEmpty: _do.when((lane, a, b) => unawaited(_do.planInto(lane, a, b))),
        onDropCard: _do.when(
          (g, lane, a, b) => _do.addSpan(g, a, b, lane: lane),
        ),
        onSpan: _do.when(_do.moveSpan),
        laneNames: _data.laneNames,
        onAddLane: _do.when(_do.addLane),
        onEditLane: _do.when(_do.editLane),
      ),
      AppView.register => RegisterView(
        now: now,
        layout: layout,
        reader: widget.reader,
        roles: _data.roles,
        onCreateClient: _do.when(_do.createClient),
        onCreateWork: _do.when(_do.createWork),
        onEditPresets: () => _select(AppView.settings),
        onCreateEpisode: _do.when(_do.createEpisode),
        onClientColor: _do.when(_do.setClientColor),
        onWorkColor: _do.when(_do.setWorkColor),
        onWrite: _do.when(_data.write),
        onUndo: _do.undo,
        onRegister: _do.when(_do.registerAll),
        preview: _do.when(_do.preview),
      ),
      AppView.stats => StatsView(
        now: now,
        layout: layout,
        reader: widget.reader,
        visible: _view == AppView.stats,
        refresh: _data.refresh,
        clientId: _data.filter.clientId,
        workId: _data.filter.workId,
        clients: _do.clientTags,
      ),
      AppView.settings => SettingsView(
        toDaysOff: _toDaysOff,
        now: now,
        store: widget.store,
        reader: widget.reader,
        paces: _data.paces,
        refresh: _data.refresh,
        onChanged: () => _data.reload(drawn: true),
        roles: _data.roles,
        onUndo: _do.when(_do.undo),
      ),
    };
  }

  /// The picked tasks' tools.
  Widget _selectionBar() {
    bool every(Iterable<TaskRow> tasks, bool Function(TaskRow t) test) =>
        tasks.isNotEmpty && tasks.every(test);
    return SelectionBar(
      selection: _data.selection,
      onApply: _do.when(_do.setStatus),
      onHold: _do.when(() => unawaited(_do.toggleHold(_data.picked))),
      onHandOff: _do.when(_do.handOff),
      onDue: _do.when(() => unawaited(_do.dueForPicked())),
      onHandedIn: _do.when(() => unawaited(_do.handedInForPicked())),
      anyHandedIn: () => _data.picked.any((t) => t.handedIn[1] != null),
      onArchive: _do.when(_do.archive),
      allArchived: () => every(_data.picked, (t) => t.archived),
      onDelete: _do.when(() => unawaited(_do.delete())),
      onEdit: _do.when(() => unawaited(_do.edit())),
      canEdit: () => oneBundle(_data.picked),
      onShare: _do.when(_do.share),
      share: () => shareActionFor(_data.picked),
      onRename: _do.when(() => unawaited(_do.renameCut())),
      onTakeOut: _do.when(_do.takeOut),
      cutCount: () => pickedCuts(_data.picked).length,
      allHandedOff: () => every(_data.picked, (t) => t.handedOff),
      allWaiting: () =>
          every(_data.picked.where((t) => t.status.isOpen), (t) => t.waiting),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final lying = constraints.maxWidth > constraints.maxHeight;
        // The screens go by the width the rail leaves them.
        final layout = ScreenLayout(
          size: SizeClass.ofWidth(
            constraints.maxWidth - (lying ? AppFrame.tabRail : 0),
          ),
          landscape: lying,
        );
        final now = widget.clock();
        final pill = TimerPill(cut: _cut, actions: _do);
        // Status bar text follows the theme: dark on light, light on dark
        // (iOS and Android both read this).
        final dark = Theme.of(context).brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(statusBarColor: Colors.transparent),
          child: ClockScope(
            clock: widget.clock,
            child: AppKeys(
              runs: {
                ShortcutAction.undo: _do.undo,
                ShortcutAction.redo: _do.redo,
                ...?_fileKeys(context),
              },
              child: AppFrame(
                lying: lying,
                tabs: AppTabs(
                  lying: lying,
                  current: switch (AppView.tabs.indexOf(
                    _view.tab ?? AppView.settings,
                  )) {
                    -1 => null,
                    final i => i,
                  },
                  onTap: _onTab,
                  tabs: [
                    for (final v in AppView.tabs)
                      (
                        key: Key('view-tab-${v.name}'),
                        icon: v.icon,
                        label: v.label,
                        main: v == AppView.register,
                      ),
                  ],
                ),
                head: _head(layout),
                screen: IndexedStack(
                  index: _view.index,
                  sizing: StackFit.expand,
                  children: [
                    // Only the screen in sight is built again; the
                    // others keep what they last showed until they are
                    // shown.
                    for (final v in AppView.values)
                      WithCard(
                        key: ValueKey(v),
                        lying: lying,
                        card: v == _view ? _card(now, beside: lying) : null,
                        child: PillHost(
                          pill: v == _view ? pill : null,
                          child: _WhenShown(
                            shown: v == _view,
                            builder: () => v == AppView.register
                                // Its foot stands under the pill.
                                ? _viewFor(v, layout)
                                : _screen(v, layout, now),
                          ),
                        ),
                      ),
                  ],
                ),
                // The picked tasks' tools, only while picking (유저
                // 2026-11-29, as the file apps' bottom bars).
                strip: ListenableBuilder(
                  listenable: _data.selection,
                  builder: (context, _) => _data.selection.picking
                      ? _PickBar(child: _selectionBar())
                      : const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The bar of the picked items' tools, along the screen's foot.
class _PickBar extends StatelessWidget {
  const _PickBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      key: const Key('pick-bar'),
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: child,
      ),
    );
  }
}

/// A tab of the shell's stack: built again only while [shown]. Hidden,
/// it keeps the widgets it last built — a write rebuilds the tab in
/// sight alone, and a hidden one catches up the moment it is shown.
class _WhenShown extends StatefulWidget {
  const _WhenShown({required this.shown, required this.builder});

  final bool shown;
  final Widget Function() builder;

  @override
  State<_WhenShown> createState() => _WhenShownState();
}

class _WhenShownState extends State<_WhenShown> {
  Widget? _last;

  @override
  Widget build(BuildContext context) =>
      widget.shown ? _last = widget.builder() : _last ??= widget.builder();
}
