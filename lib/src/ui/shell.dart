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
import 'client_chip.dart';
import 'document_menu.dart';
import 'empty_start.dart';
import 'filter.dart';
import 'other_devices.dart';
import 'due_button.dart';
import 'selection_bar.dart';
import 'theme.dart';
import 'undo.dart';
import 'widgets.dart';
import 'views/dashboard_view.dart';
import 'views/register_view.dart';
import 'views/settings_view.dart';
import 'views/sheet_view.dart';
import 'views/stats_view.dart';
import 'views/work_time_card.dart';
import 'views/timeline_view.dart';
import 'views/work_view.dart';
import 'text/strings.dart';
import 'fit_text.dart';
import 'notice.dart';
import 'plan_actions.dart';
import 'timer_dock.dart';

/// The app's views: the list, the production timeline, the user's own
/// work on parallel lanes, registration and settings.
enum AppView {
  // First on the bar, as an icon (유저 2026-11-28).
  dashboard(S.viewDashboard, Icons.dashboard_outlined),
  list(S.viewList),
  timeline(S.tabSchedule),
  work(S.tabPlan),
  register(S.viewRegister),
  stats(S.viewStats),
  settings(S.viewSettings);

  const AppView(this.word, [this.icon]);

  final S word;

  /// Shown in place of the word on the bar (the word is its tooltip).
  final IconData? icon;

  String get label => word.t;
}

/// App frame: a top bar, the current view, and the view switcher along
/// the bottom — the same on every screen.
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
    final session = widget.session;
    if (session == null) return null;
    final menu = DocumentMenu(session: session, picker: widget.picker);
    void run(Future<void> Function(BuildContext) job) =>
        unawaited(job(context));
    return {
      ShortcutAction.fileNew: () => run(menu.newDocument),
      ShortcutAction.fileOpen: () => run(menu.open),
      ShortcutAction.fileSave: () =>
          run(menu.browser ? menu.saveAs : menu.saveNow),
      ShortcutAction.fileSaveAs: () => run(menu.saveAs),
    };
  }

  /// The shared filter: the list, both charts and the statistics.
  Widget _filterButton() => FilterButton(
    filter: _data.filter,
    onChanged: (f) => _data.filter = f,
    clients: _clientTags,
    works: {
      for (final w in _data.works.entries)
        if (_data.groups.any((g) => g.workId == w.key)) w.key: w.value.title,
    },
  );

  List<Widget> _toolbar() => [
    ToolbarButton(
      key: const Key('sort-by-due'),
      label: S.sortByDue.t,
      icon: Icons.sort,
      selected: false,
      onTap: _do.when(_do.sortByDue),
    ),
    _filterButton(),
  ];

  Map<int, ClientTag> get _clientTags => {
    for (final e in _data.clients.entries) e.key: clientTag(e.value),
  };

  void _select(AppView v) {
    if (v != _view) setState(() => _view = v);
  }

  /// A unit for the list to open and bring into sight.
  final _reveal = ValueNotifier<String?>(null);

  /// The dashboard's 「go to the card」: the list, that card open.
  void _openCard(PartGroup g) {
    _select(AppView.list);
    _reveal.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal.value = g.key);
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
    final toolbar = _toolbar();
    // One wiring for every view that opens a unit's details.
    final wiring = _do.wiring(
      onPickCut: widget.timer == null ? null : _cut.pick,
    );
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
        showDone: _data.filter.showDone,
        wiring: wiring,
        toolbar: toolbar,
        onReorder: _do.when(_do.reorder),
        reveal: _reveal,
      ),
      AppView.timeline => TimelineView(
        open: _data.opened[RulerTab.timeline],
        parts: shown,
        toolbar: toolbar,
        onReorder: _do.when(_do.reorder),
        onDue: _do.when(_do.setDue),
        now: now,
        layout: layout,
        days: _data.days,
        selection: _data.selection,
        onSchedule: _do.when(_do.schedule),
        details: (g) => wiring.details(g, client: true),
        events: _data.events,
        cardEvents: _data.cardEvents,
        onNewEvent: _do.when(_do.newEvent),
        onEvent: _do.when(_do.editEvent),
        onRulerPress: _do.when(_do.newRulerEvent),
      ),
      AppView.work => WorkView(
        open: _data.opened[RulerTab.work],
        lanes: _data.lanes,
        wiring: wiring,
        // The same filter as the list's and the schedule chart's.
        parts: {for (final g in shown) g.key: g},
        toolbar: [_filterButton()],
        now: now,
        layout: layout,
        days: _data.days,
        onRulerPress: _do.when(_do.newRulerEvent),
        onRulerEvent: _do.when(_do.editEvent),
        onPin: _do.when(_do.pinLane),
        onClearPins: _do.when(_do.clearPins),
        onPlan: _do.when(_do.plan),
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
        clients: _clientTags,
        filter: _filterButton(),
      ),
      AppView.settings => SettingsView(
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
        final layout = ScreenLayout.of(
          constraints.maxWidth,
          constraints.maxHeight,
        );
        final selectionBar = _selectionBar();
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
              child: Scaffold(
                body: SafeArea(
                  bottom: false,
                  child: Column(
                    children: [
                      _TopBar(
                        title: widget.session == null
                            ? null
                            : ValueListenableBuilder<RemoteCheck?>(
                                valueListenable:
                                    widget.remote ??
                                    ValueNotifier<RemoteCheck?>(null),
                                builder: (context, remote, _) => Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: DocumentMenu(
                                        session: widget.session!,
                                        picker: widget.picker,
                                        remote: remote,
                                        recheck: SaveState.recheckOf(
                                          widget.session!,
                                          widget.remote,
                                        ),
                                      ),
                                    ),
                                    if ((widget.reader, widget.deviceId) case (
                                      final r?,
                                      final id?,
                                    ))
                                      OtherDevices(
                                        reader: r,
                                        self: id,
                                        now: widget.clock,
                                        refresh: _data.refresh,
                                      ),
                                  ],
                                ),
                              ),
                        undo: switch (_data.history) {
                          final h? => UndoButtons(
                            history: h,
                            onUndo: _do.undo,
                            onRedo: _do.redo,
                          ),
                          null => null,
                        },
                      ),
                      Expanded(
                        child: IndexedStack(
                          index: _view.index,
                          sizing: StackFit.expand,
                          children: [
                            // Only the tab in sight is built again; the
                            // others keep what they last showed until
                            // they are shown.
                            for (final v in AppView.values)
                              _WhenShown(
                                key: ValueKey(v),
                                shown: v == _view,
                                builder: () => _viewFor(v, layout),
                              ),
                          ],
                        ),
                      ),
                      // The picked items' tools, above the timer, only
                      // while something is picked (유저 2026-11-29, as the
                      // file apps' bottom bars).
                      ListenableBuilder(
                        listenable: _data.selection,
                        builder: (context, _) => _data.selection.isEmpty
                            ? const SizedBox.shrink()
                            : _PickBar(child: selectionBar),
                      ),
                      TimerDock(cut: _cut, actions: _do),
                    ],
                  ),
                ),
                bottomNavigationBar: _BottomBar(
                  child: ViewSwitcher(
                    key: const Key('view-switch'),
                    current: _view,
                    onSelect: _select,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({this.title, this.undo});

  /// ↶ ↷ on the right.
  final Widget? undo;

  /// The document's name and file menu, after the app name.
  final Widget? title;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          // The app's name whole, always; the document's name gives way.
          child: Row(
            spacing: 10,
            children: [
              const Text(
                'Anisched',
                key: Key('app-name'),
                maxLines: 1,
                softWrap: false,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              Expanded(
                child: Align(alignment: Alignment.centerLeft, child: title),
              ),
              ?undo,
            ],
          ),
        ),
      ),
    );
  }
}

/// The bar of the picked items' tools, over the timer.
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

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: SizedBox(height: 44, child: child),
        ),
      ),
    );
  }
}

/// Row of view buttons sharing the full width. The current one is marked
/// by its fill colour only.
class ViewSwitcher extends StatelessWidget {
  const ViewSwitcher({
    super.key,
    required this.current,
    required this.onSelect,
  });

  final AppView current;
  final ValueChanged<AppView> onSelect;

  @override
  Widget build(BuildContext context) {
    final buttons = [
      for (final v in AppView.values)
        _ViewButton(
          key: Key('view-tab-${v.name}'),
          view: v,
          selected: v == current,
          onTap: () => onSelect(v),
        ),
    ];
    return Row(
      spacing: 4,
      children: [for (final b in buttons) Expanded(child: b)],
    );
  }
}

class _ViewButton extends StatelessWidget {
  const _ViewButton({
    super.key,
    required this.view,
    required this.selected,
    required this.onTap,
  });

  final AppView view;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final ink = Theme.of(context).colorScheme.onSurface;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? c.selected : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          hoverColor: c.hover,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40, minWidth: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Center(
                widthFactor: 1,
                child: switch (view.icon) {
                  final icon? => Tooltip(
                    message: view.label,
                    child: Icon(
                      icon,
                      size: 20,
                      color: selected ? ink : c.muted,
                    ),
                  ),
                  null => _TabWord(view.label, color: selected ? ink : c.muted),
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A tab's word: on one line when it fits; a word of two parts that does
/// not (「작업 예정」 on a phone) wraps to two short lines rather than be
/// cut; anything still too long condenses ([FitText]).
class _TabWord extends StatelessWidget {
  const _TabWord(this.word, {required this.color});

  final String word;
  final Color color;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final style = TextStyle(fontSize: 14, color: color);
      final cut = word.indexOf(' ');
      if (cut < 0 || widestText(context, [word], style) <= box.maxWidth) {
        return FitText(word, textAlign: TextAlign.center, style: style);
      }
      final small = style.copyWith(fontSize: 12, height: 1.15);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FitText(
            word.substring(0, cut),
            textAlign: TextAlign.center,
            style: small,
          ),
          FitText(
            word.substring(cut + 1),
            textAlign: TextAlign.center,
            style: small,
          ),
        ],
      );
    },
  );
}

/// A tab of the shell's stack: built again only while [shown]. Hidden,
/// it keeps the widgets it last built — a write rebuilds the tab in
/// sight alone, and a hidden one catches up the moment it is shown.
class _WhenShown extends StatefulWidget {
  const _WhenShown({super.key, required this.shown, required this.builder});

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
