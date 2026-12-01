import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../controllers/unit_bundles.dart';
import '../../core/size_class.dart';
import '../../models/lanes.dart';
import '../../services/device_settings.dart';
import '../../models/progress.dart';
import '../due_button.dart';
import '../hold.dart';
import '../format.dart';
import '../selection.dart';
import '../theme.dart';
import '../widgets.dart';
import '../client_chip.dart';
import '../kept.dart';
import 'chart.dart';
import '../event_editor.dart';
import '../palette.dart';
import '../text/strings.dart';
import '../fit_text.dart';

/// The production schedule only: one bar per unit from kickoff to
/// deadline, the deadline's D-day on the right of the name. Dragging a
/// bar's end moves the kickoff or the deadline. Units bundled in the list
/// (one part's LO and 原画, [bundleUnits]) share one row, every stage's
/// bar on it named by its stage; opened, the row lists its stages as rows
/// of their own, as the list does.
class TimelineView extends StatefulWidget {
  const TimelineView({
    super.key,
    required this.parts,
    required this.now,
    required this.layout,
    this.days = const ChartDays(),
    this.onSchedule,
    this.selection,
    this.toolbar,
    this.onReorder,
    this.onDue,
    this.details,
    this.events = const {},
    this.cardEvents = const {},
    this.onNewEvent,
    this.onEvent,
    this.onRulerPress,
    this.onRulerEvent,
  });

  /// Dated events by episode (null: on no episode), shown on that
  /// episode's rows.
  final Map<int?, List<EventRow>> events;

  /// Events of one card, by its key, shown on that card's bar alone.
  final Map<String, List<EventRow>> cardEvents;

  /// A long press on a row's day: a new event there.
  final void Function(PartGroup group, DateTime day)? onNewEvent;

  /// An event tapped: edit or remove it.
  final ValueChanged<EventRow>? onEvent;

  /// A unit's details (the list's own, from the shell's wiring), opened
  /// under its row across the whole board by a tap on the row's label.
  final Widget Function(PartGroup group)? details;

  /// Sets a unit's deadline (tap on its D label).
  final void Function(PartGroup group, DateTime due)? onDue;

  /// Turns on the rows' drag grips; gets the shown keys in their new order.
  final ValueChanged<List<String>>? onReorder;

  /// Controls before the pager (the shell's sort and filter buttons);
  /// null shows the row count.
  final List<Widget>? toolbar;

  /// Units in display order.
  final List<PartGroup> parts;
  final DateTime now;
  final ScreenLayout layout;

  /// Rest weekdays, days off and holidays for the background.
  final ChartDays days;

  /// Saves a dragged kickoff and deadline (local days); null keeps the
  /// bars fixed.
  final void Function(PartGroup group, DateTime kickoff, DateTime due)?
  onSchedule;

  final TaskSelection? selection;

  /// The date ruler's long press (a new event of no episode: a day off,
  /// a note) and its events' taps.
  final ValueChanged<DateTime>? onRulerPress;
  final ValueChanged<EventRow>? onRulerEvent;

  @override
  State<TimelineView> createState() => _TimelineViewState();
}

/// One timeline row: a unit, a bundle of a unit's stages, or one stage of
/// an opened bundle ([inner]).
class _Row {
  const _Row(this.group, {this.bundle, this.inner = false});

  /// The unit (a bundle's lead: its D).
  final PartGroup group;
  final UnitBundle? bundle;
  final bool inner;

  String get key => bundle?.key ?? group.key;

  /// What a pick on the row takes: every stage of a bundle.
  PartGroup get whole => bundle?.together ?? group;
}

class _TimelineViewState extends State<TimelineView> {
  /// The unit opened under its row, if any.
  String? _open;

  /// Bundles opened into their stages' rows.
  final _expanded = <String>{};

  void _toggle(PartGroup g) =>
      setState(() => _open = _open == g.key ? null : g.key);

  void _toggleBundle(String key) => setState(
    () => _expanded.contains(key) ? _expanded.remove(key) : _expanded.add(key),
  );

  /// [parts] as rows: bundled as the list bundles them, an opened
  /// bundle's stages under it.
  List<_Row> _rowsOf(List<PartGroup> parts) => [
    for (final b in bundleUnits(parts))
      if (b.single)
        _Row(b.lead)
      else ...[
        _Row(b.lead, bundle: b),
        if (_expanded.contains(b.key))
          for (final s in b.stages) _Row(s, inner: true),
      ],
  ];

  /// The running view's days; only the board's date parts follow it.
  late final _window = RunningWindow(widget.now, widget.layout.size);

  @override
  void didUpdateWidget(TimelineView old) {
    super.didUpdateWidget(old);
    _window.update(widget.now, widget.layout.size);
  }

  @override
  void dispose() {
    _window.dispose();
    super.dispose();
  }

  double get _labelWidth => switch (widget.layout.size) {
    SizeClass.wide => 250,
    SizeClass.medium => 210,
    SizeClass.narrow => 150,
  };

  ToolbarBasis get _basis =>
      ToolbarBasis(Icons.factory_outlined, S.plannedDates.t);

  /// The chart's tools: the shell's (sort, filter), today and the zoom
  /// (not in the month view), the month view and the ruler's rows.
  List<Widget> _tools({required bool band}) => [
    ...?widget.toolbar,
    if (!band) ...[
      const TodayButton(),
      ValueListenableBuilder<int>(
        valueListenable: _window.shown,
        builder: (context, shown, _) => ZoomDrag(days: shown),
      ),
    ],
    const ChartPeriodPicker(),
    const RulerRowsButton(tab: RulerTab.timeline),
  ];

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final rows = _rowsOf(widget.parts);
    return ColoredBox(
      color: c.panel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The tools in one row at the right, wrapped onto a second
          // when they do not fit — in both views, on every screen
          // (유저 2026-11-29).
          ValueListenableBuilder<ChartPeriod>(
            valueListenable: chartPeriod,
            builder: (context, span, _) => ViewToolbar(
              basis: _basis,
              children: _tools(band: span != ChartPeriod.running),
            ),
          ),
          Expanded(
            child: ValueListenableBuilder<ChartPeriod>(
              valueListenable: chartPeriod,
              builder: (context, span, _) => span != ChartPeriod.running
                  ? PeriodStack(
                      labelWidth: _labelWidth,
                      span: span,
                      current: widget.now,
                      first: _first(span),
                      last: _last,
                      band: (context, w) => _board(
                        context,
                        FixedWindow(w),
                        _rowsOf([
                          for (final g in widget.parts)
                            if (_inWindow(g, w)) g,
                        ]),
                        band: span,
                      ),
                    )
                  : ValueListenableBuilder<int>(
                      valueListenable: _window.shown,
                      // The viewport only needs the day count (a zoom).
                      builder: (context, shown, board) => ChartViewport(
                        days: shown,
                        labelWidth: _labelWidth,
                        child: board!,
                      ),
                      child: _board(context, _window, rows),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// One board of [rows] over [window]: the running view's, or one
  /// month's in the month view (shrink-wrapped, not reordered).
  Widget _board(
    BuildContext context,
    ValueListenable<ChartWindow> window,
    List<_Row> rows, {
    ChartPeriod? band,
  }) => ChartBoard(
    window: window,
    // A band names its month or year in the corner, not in the ruler.
    ruler: band == null
        ? rulerRows[RulerTab.timeline]
        : PeriodRuler(rulerRows[RulerTab.timeline]!, band),
    corner: band == null
        ? null
        : PeriodCorner(
            start: window.value.start,
            span: band,
            rows: rulerRows[RulerTab.timeline]!,
          ),
    onDayTap: widget.onRulerPress,
    onDayEvent: widget.onRulerEvent ?? widget.onEvent,
    shrinkWrap: band != null,
    today: widget.now,
    days: widget.days,
    labelWidth: _labelWidth,
    rowCount: rows.length,
    rowKey: (i) => ValueKey(rows[i].key),
    // A row shows its cards (as the document handed them back), their
    // events, whether it is open, and the minute; an opened row's
    // details read more, so it is built every time.
    rowMadeOf: (i) {
      final r = rows[i];
      final now = widget.now;
      return [
        if (r.bundle == null && _open == r.key) Kept.always(),
        for (final g in r.bundle?.stages ?? [r.group]) ...[
          g,
          stageColor(g.stageName),
          widget.events[g.episodeId],
          widget.cardEvents[g.key],
        ],
        r.inner,
        r.bundle != null && _expanded.contains(r.key),
        if (band == null && widget.onReorder != null && !r.inner) i,
        widget.selection,
        widget.onSchedule == null,
        widget.onNewEvent == null,
        widget.onEvent == null,
        widget.onDue == null,
        widget.details == null,
        DateTime(now.year, now.month, now.day, now.hour, now.minute),
        appLang.value,
      ];
    },
    onReorder: band != null || widget.onReorder == null
        ? null
        : (from, to) {
            // A bundle moves all its stages; an opened bundle's stage
            // rows go with it.
            final moved = [...rows];
            moved.insert(to, moved.removeAt(from));
            widget.onReorder!([
              for (final r in moved)
                if (!r.inner)
                  for (final s in r.bundle?.stages ?? [r.group]) s.key,
            ]);
          },
    label: (context, i) {
      final r = rows[i];
      return _TimelineLabel(
        index: band != null || widget.onReorder == null || r.inner ? null : i,
        group: r.group,
        bundle: r.bundle,
        inner: r.inner,
        now: widget.now,
        onDue: widget.onDue,
        selection: widget.selection,
        open: r.bundle != null ? _expanded.contains(r.key) : _open == r.key,
        onOpen: r.bundle != null
            ? () => _toggleBundle(r.key)
            : (widget.details == null ? null : () => _toggle(r.group)),
      );
    },
    bars: (context, i, window) {
      final r = rows[i];
      final b = r.bundle;
      if (b == null) return _bars(context, r.group, window);
      // Every stage's bar on the one row, in stage order, each named by
      // its stage; where they overlap the row splits into thinner
      // tracks ([rowTracks]); the episode's events once.
      final tracks = rowTracks([for (final s in b.stages) ?_span(s)]);
      return [
        for (final (n, s) in b.stages.indexed)
          ..._bars(
            context,
            s,
            window,
            stage: true,
            events: n == 0,
            track: tracks[s.key],
            onTap: () => _toggleBundle(b.key),
          ),
      ];
    },
    below: widget.details == null
        ? null
        : (context, i) => rows[i].bundle == null && _open == rows[i].key
              ? widget.details!(rows[i].group)
              : null,
  );

  /// [g]'s bar as a span, when it has both dates the right way round.
  static Span? _span(PartGroup g) {
    final s = g.kickoffAt;
    final e = g.dueAt;
    if (s == null || e == null || e.isBefore(s)) return null;
    return Span(g.key, s, e);
  }

  /// The unit's bar falls in [w] (the month view's rows).
  static bool _inWindow(PartGroup g, ChartWindow w) {
    final s = g.kickoffAt;
    final e = g.dueAt;
    if (s == null || e == null) return false;
    return w.indexOf(e) >= 0 && w.indexOf(s) < w.days;
  }

  /// The banded views run from last month (last year) to the last
  /// deadline's band (at least two months on).
  DateTime _first(ChartPeriod span) => span == ChartPeriod.year
      ? DateTime(widget.now.year - 1)
      : DateTime(widget.now.year, widget.now.month - 1);

  DateTime get _last {
    var last = DateTime(widget.now.year, widget.now.month + 2);
    for (final g in widget.parts) {
      final d = g.dueAt?.toLocal();
      if (d != null && d.isAfter(last)) last = DateTime(d.year, d.month);
    }
    return last;
  }

  /// [g]'s bar, its episode's events and its own. On a bundle's row the
  /// bar is named by its [stage] and a tap opens the bundle ([onTap]).
  List<Widget> _bars(
    BuildContext context,
    PartGroup g,
    ValueListenable<ChartWindow> window, {
    bool stage = false,
    bool events = true,
    ({int track, int of})? track,
    VoidCallback? onTap,
  }) {
    final start = g.kickoffAt;
    final end = g.dueAt;
    final dated = start != null && end != null && !end.isBefore(start);
    final handed = !g.status.isOpen; // submitted or done
    final onSchedule = widget.onSchedule;
    final onNew = widget.onNewEvent;
    bool onBar(DateTime d) =>
        dated &&
        !chartDay(d).isBefore(chartDay(start)) &&
        !chartDay(d).isAfter(chartDay(end));
    return [
      if (dated)
        ChartBar(
          key: Key(stage ? 'tl-stage-bar-${g.key}' : 'tl-bar-${g.key}'),
          window: window,
          start: start,
          end: end,
          color: stageColor(g.stageName),
          textColor: barInk,
          stage: stageText(g.stageName),
          hint: barHint(g, start, end),
          track: track?.track ?? 0,
          tracks: track?.of ?? 1,
          faded: handed || (g.waiting > 0 && g.inHand == 0),
          onDates: onSchedule == null ? null : (s, e) => onSchedule(g, s, e),
          // A tap on the bar opens the row (as the work tab's bars do).
          onTap:
              onTap ??
              (widget.details == null
                  ? null
                  : () => setState(() => _open = g.key)),
          // A long press on the bar puts an event on that day, for this
          // card; the row's days off the bar do nothing.
          onLongPressDay: onNew == null ? null : (d) => onNew(g, d),
        ),
      // The episode's own events (once on a bundle's row), then this
      // card's alone.
      for (final e in [
        if (events) ...?widget.events[g.episodeId],
        ...?widget.cardEvents[g.key],
      ])
        ChartDayBox(
          key: Key('tl-event-${g.key}-${e.id}'),
          window: window,
          day: e.date,
          minWidth: 72,
          // Over the bar, the bar's long press (an event) goes on.
          onLongPressDay: onNew == null
              ? null
              : (d) {
                  if (onBar(d)) onNew(g, d);
                },
          child: EventMark(
            event: e,
            onBar: onBar(e.date),
            onTap: widget.onEvent == null ? null : () => widget.onEvent!(e),
          ),
        ),
    ];
  }
}

/// An event in its day cell: a small flag and its title, inside the bar
/// when it falls on it (ink on the bar), else a chip of its own.
class EventMark extends StatelessWidget {
  const EventMark({
    super.key,
    required this.event,
    required this.onBar,
    this.onTap,
  });

  final EventRow event;
  final bool onBar;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final ink = onBar ? barInk : Theme.of(context).colorScheme.onSurface;
    final time = event.timeMinutes;
    return Tooltip(
      // Hover only: a long press belongs to the bar under it (an event).
      triggerMode: TooltipTriggerMode.manual,
      message: [
        if (time != null) eventTimeLabel(time),
        event.title,
        if (event.note != null) event.note!,
      ].join('  '),
      child: GestureDetector(
        onTap: onTap,
        child: DecoratedBox(
          decoration: onBar
              ? const BoxDecoration()
              : BoxDecoration(
                  color: c.panelAlt,
                  border: Border.all(color: c.line),
                  borderRadius: BorderRadius.circular(4),
                ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            // The flag, then the title in what is left; a cell narrower
            // than the flag (a year's band) clips it, never overflows.
            child: ClipRect(
              child: Stack(
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Icon(Icons.flag, size: 10, color: ink),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 11),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FitText(
                        event.title,
                        tooltip: false,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TimelineLabel extends StatelessWidget {
  const _TimelineLabel({
    this.index,
    required this.group,
    required this.now,
    this.selection,
    this.onDue,
    this.open = false,
    this.onOpen,
    this.bundle,
    this.inner = false,
  });

  /// The row is this bundle's: its stages named, a pick takes them all.
  final UnitBundle? bundle;

  /// One stage of an opened bundle, set in under it.
  final bool inner;

  final void Function(PartGroup group, DateTime due)? onDue;

  /// Its details are open below.
  final bool open;

  /// Opens or closes the details (a tap, when nothing is being picked).
  final VoidCallback? onOpen;

  /// Row index for the drag grip; null hides it.
  final int? index;
  final PartGroup group;
  final DateTime now;
  final TaskSelection? selection;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final g = group;
    final whole = bundle?.together ?? g;
    final due = dueLabel(g.dueAt, now, g.status);
    final sel = selection;
    final stages = bundle == null
        ? stageText(g.stageName)
        : [for (final s in bundle!.stages) stageText(s.stageName)].join(' · ');
    final Widget label = Padding(
      padding: EdgeInsets.only(
        left: inner ? 26 : (index == null ? 10 : 0),
        right: 10,
      ),
      // No gap before the work's band: it sits right after the grip (or
      // at the cell's edge) — the gap is the band's own, after it.
      child: Row(
        children: [
          if (index != null)
            ReorderableDragStartListener(
              index: index!,
              child: MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: SizedBox(
                  key: Key('tl-grip-${g.key}'),
                  width: 20,
                  height: 46,
                  child: Icon(Icons.drag_indicator, size: 16, color: c.faint),
                ),
              ),
            ),
          // A work with a colour wears it as a band at the cell's left,
          // right after the grip; the band's room is kept for one
          // without, so names line up.
          Expanded(
            child: ColorBand(
              color: switch (g.workColor) {
                final argb? => Color(argb),
                null => null,
              },
              radius: 0,
              gap: 6,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FitText.rich(
                    tooltip: false,
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${g.workTitle} ${g.episodeNumber} ',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(
                          text: stages,
                          style: TextStyle(color: c.muted),
                        ),
                      ],
                    ),
                    style: const TextStyle(fontSize: 13),
                  ),
                  if (partCutsLine(g).isNotEmpty)
                    FitText(
                      partCutsLine(g),
                      tooltip: false,
                      style: TextStyle(fontSize: 11, color: c.muted),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          // Two lines: days left (to the production deadline) over cuts
          // left. At most 72 wide; long words (6 j de retard) shrink.
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 72),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  DueButton(
                    key: Key('tl-due-${g.key}'),
                    title: S.pickDue.t,
                    due: g.dueAt,
                    near: g.kickoffAt,
                    onPicked: onDue == null ? null : (d) => onDue!(g, d),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            due.text,
                            style: TextStyle(
                              fontSize: 12,
                              color: due.tone == DueTone.late
                                  ? Theme.of(context).colorScheme.error
                                  : null,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          RoundBadge(g.dueRevision),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(
                      cutsLeftLabel(g),
                      key: Key('tl-left-${g.key}'),
                      style: TextStyle(fontSize: 11, color: c.muted),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    final opened = open;
    return ListenableBuilder(
      listenable: sel ?? const _Quiet(),
      builder: (context, child) => Material(
        color: sel != null && sel.of(whole) != Picked.none
            ? c.selected
            : (opened ? c.hover : Colors.transparent),
        child: InkWell(
          key: Key('tl-label-${bundle?.key ?? g.key}'),
          onLongPress: sel == null ? null : () => sel.toggleGroup(whole),
          // A tap picks while picking; otherwise it opens the details.
          onTap: sel != null && !sel.isEmpty
              ? () => sel.toggleGroup(whole)
              : onOpen,
          child: child,
        ),
      ),
      child: label,
    );
  }
}

/// A listenable that never fires (no selection).
class _Quiet implements Listenable {
  const _Quiet();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
