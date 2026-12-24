import 'package:flutter/material.dart';

import '../controllers/catalogue_controller.dart';
import '../controllers/view_filter.dart';
import '../core/size_class.dart';
import 'app_window.dart';
import 'fit_text.dart';
import 'format.dart';
import 'plan_actions.dart';
import 'sliding_row.dart';
import 'text/strings.dart';
import 'theme.dart';
import 'views/chart.dart';
import 'widgets.dart';

/// The screens the 「보기」 window serves, each with its own share of it.
enum Viewed {
  schedule,
  work,

  /// The statistics: whose work is counted.
  stats;

  bool get isChart => this != stats;
}

/// The deadline windows' words.
extension DueRangeWords on DueRange {
  S get word => switch (this) {
    DueRange.all => S.fAll,
    DueRange.today => S.today,
    DueRange.late => S.fLate,
    DueRange.within3 => S.fWithin3,
    DueRange.within14 => S.fWithin14,
    DueRange.later => S.fLater,
  };
}

/// The 「보기」 window (docs/redesign): everything that changes how a
/// screen shows the work, each choice by its name, in one place for every
/// screen. A choice shows at once behind the window, which stays.
///
/// [asList] is the schedule's shape now, [onShape] picks it.
Future<void> showViewWindow(
  BuildContext context, {
  required Viewed of,
  required CatalogueController data,
  required PlanActions act,
  required SizeClass size,
  required bool Function() asList,
  required ValueChanged<bool> onShape,
}) => showAppWindow<void>(
  context,
  key: const Key('view-window'),
  title: S.view.t,
  builder: (context) => StatefulBuilder(
    builder: (context, redraw) => ListenableBuilder(
      listenable: Listenable.merge([data, chartView, chartPeriod, rulerRows]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (of == Viewed.schedule)
            _Group(S.viewShape.t, [
              for (final (list, icon, word) in [
                (false, Icons.view_timeline_outlined, S.shapeBars),
                (true, Icons.view_list_outlined, S.viewList),
              ])
                ChoicePill(
                  key: Key(list ? 'shape-list' : 'shape-bars'),
                  label: word.t,
                  icon: icon,
                  selected: asList() == list,
                  onTap: () => redraw(() => onShape(list)),
                ),
            ]),
          if (of.isChart)
            _daysShown(data, size, charted: !asList() || of == .work),
          ..._filter(data, act, of),
          if (of == Viewed.schedule)
            _Group(S.order.t, [
              ChoicePill(
                key: const Key('sort-by-due'),
                label: S.sortByDue.t,
                icon: Icons.sort,
                onTap: act.when(act.sortByDue),
              ),
            ]),
          if (of == Viewed.work && (data.lanes?.pinned.isNotEmpty ?? false))
            _Group(S.lanes.t, [
              ChoicePill(
                key: const Key('lanes-auto'),
                label: S.autoPlace.t,
                icon: Icons.auto_fix_high,
                onTap: act.when(act.clearPins),
              ),
            ]),
          if (of.isChart) ..._dates(charted: !asList() || of == .work),
        ],
      ),
    ),
  ),
);

/// How many days at once. Not [charted] (the list), or in the banded
/// views, it stays where it is, off.
Widget _daysShown(
  CatalogueController data,
  SizeClass size, {
  required bool charted,
}) {
  final running = chartPeriod.value == ChartPeriod.running;
  final shown = ChartWindow.of(data.clock(), size, chartView.value).shown;
  return _Group(
    S.daysShown.t,
    on: charted && running,
    [
      for (final MapEntry(key: days, value: word) in daysAtOnce().entries)
        ChoicePill(
          key: Key('days-$days'),
          label: word,
          selected: shown == days,
          onTap: () => chartView.value = chartView.value.zoomed(days),
        ),
    ],
    // A pinch and Ctrl + wheel do the same; these are for the rest.
    tail: [
      for (final zoomIn in [false, true])
        IconButton(
          key: Key(zoomIn ? 'zoom-in' : 'zoom-out'),
          tooltip: (zoomIn ? S.zoomIn : S.zoomOut).t,
          onPressed: () =>
              chartView.value = chartView.value.stepped(shown, zoomIn: zoomIn),
          icon: Icon(zoomIn ? Icons.zoom_in : Icons.zoom_out, size: 22),
        ),
    ],
  );
}

/// How the dates are laid, and the ruler's rows.
List<Widget> _dates({required bool charted}) {
  final rows = rulerRows.value;
  return [
    _Group(S.dateLayout.t, on: charted, [
      for (final p in ChartPeriod.values)
        ChoicePill(
          key: Key('chart-span-${p.name}'),
          label: p.label,
          icon: p.icon,
          selected: chartPeriod.value == p,
          onTap: () => chartPeriod.value = p,
        ),
    ]),
    _Group(S.rulerRows.t, on: charted, [
      for (final (row, word, on, flipped) in [
        (
          'year',
          S.rulerYear,
          rows.year,
          (year: !rows.year, month: rows.month, weekday: rows.weekday),
        ),
        (
          'month',
          S.rulerMonth,
          rows.month,
          (year: rows.year, month: !rows.month, weekday: rows.weekday),
        ),
        (
          'weekday',
          S.rulerWeekday,
          rows.weekday,
          (year: rows.year, month: rows.month, weekday: !rows.weekday),
        ),
      ])
        ChoicePill(
          key: Key('ruler-row-$row'),
          label: word.t,
          selected: on,
          onTap: () => rulerRows.value = flipped,
        ),
    ]),
  ];
}

/// The shared filter. A picked client, title or deadline pressed again
/// is let go.
List<Widget> _filter(CatalogueController data, PlanActions act, Viewed of) {
  final f = data.filter;
  void set(ViewFilter next) => data.filter = next;
  final clients = act.clientTags;
  final works = data.worksInHand;
  return [
    if (clients.isNotEmpty)
      _Group(S.client.t, [
        for (final MapEntry(key: id, value: c) in clients.entries)
          ChoicePill(
            key: Key('filter-client-$id'),
            label: c.name,
            dot: c.color,
            selected: f.clientId == id,
            onTap: () =>
                set(f.copyWith(clientId: () => f.clientId == id ? null : id)),
          ),
      ]),
    if (works.isNotEmpty)
      _Group(S.title.t, [
        for (final MapEntry(key: id, value: title) in works.entries)
          ChoicePill(
            key: Key('filter-work-$id'),
            label: title,
            selected: f.workId == id,
            onTap: () =>
                set(f.copyWith(workId: () => f.workId == id ? null : id)),
          ),
      ]),
    if (of.isChart) ...[
      _Group(S.due.t, [
        for (final r in DueRange.values)
          if (r != DueRange.all)
            ChoicePill(
              key: Key('filter-due-${r.name}'),
              label: r.word.t,
              selected: f.range == r,
              onTap: () =>
                  set(f.copyWith(range: f.range == r ? DueRange.all : r)),
            ),
      ]),
      _Group(S.alsoShow.t, [
        ChoicePill(
          key: const Key('filter-done'),
          label: S.alsoDone.t,
          selected: f.showDone,
          onTap: () => set(f.copyWith(showDone: !f.showDone)),
        ),
        ChoicePill(
          key: const Key('filter-dropped'),
          label: S.alsoDropped.t,
          selected: f.showHandedOff,
          onTap: () => set(f.copyWith(showHandedOff: !f.showHandedOff)),
        ),
        ChoicePill(
          key: const Key('filter-archived'),
          label: S.alsoArchived.t,
          selected: f.showArchived,
          onTap: () => set(f.copyWith(showArchived: !f.showArchived)),
        ),
      ]),
    ],
  ];
}

/// The filters now on, by name over the screen they narrow; a press turns
/// one off. None on: no row.
class FilterChips extends StatelessWidget {
  const FilterChips({
    super.key,
    required this.of,
    required this.data,
    required this.act,
  });

  final Viewed of;
  final CatalogueController data;
  final PlanActions act;

  @override
  Widget build(BuildContext context) {
    final f = data.filter;
    final scheme = Theme.of(context).colorScheme;
    final on = <(String, String, ViewFilter)>[
      if (f.clientId case final id?)
        (
          'client',
          act.clientTags[id]?.name ?? '',
          f.copyWith(clientId: () => null),
        ),
      if (f.workId case final id?)
        ('work', data.works[id]?.title ?? '', f.copyWith(workId: () => null)),
      if (of.isChart) ...[
        if (f.range != DueRange.all)
          ('due', f.range.word.t, f.copyWith(range: DueRange.all)),
        if (f.showDone) ('done', S.alsoDone.t, f.copyWith(showDone: false)),
        if (f.showHandedOff)
          ('dropped', S.alsoDropped.t, f.copyWith(showHandedOff: false)),
        if (f.showArchived)
          ('archived', S.alsoArchived.t, f.copyWith(showArchived: false)),
      ],
    ];
    if (on.isEmpty) return const SizedBox.shrink();
    return ColoredBox(
      key: const Key('filter-chips'),
      color: AppColors.of(context).panel,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: SlidingRow(
          children: [
            for (final (key, name, off) in on)
              Material(
                color: scheme.onSurface,
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: Key('chip-$key'),
                  onTap: () => data.filter = off,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                    child: Row(
                      spacing: 5,
                      children: [
                        Text(
                          name,
                          style: TextStyle(fontSize: 13, color: scheme.surface),
                        ),
                        Icon(Icons.close, size: 16, color: scheme.surface),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A named group of choices, its [tail] at the name's right. Not [on]: in
/// its place, but faint and still.
class _Group extends StatelessWidget {
  const _Group(
    this.name,
    this.children, {
    this.tail = const [],
    this.on = true,
  });

  final String name;
  final List<Widget> children;
  final List<Widget> tail;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final body = Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: tail.isEmpty ? 26 : 40,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.of(context).muted,
                    ),
                  ),
                ),
                ...tail,
              ],
            ),
          ),
          Wrap(spacing: 7, runSpacing: 7, children: children),
        ],
      ),
    );
    return on
        ? body
        : IgnorePointer(child: Opacity(opacity: 0.35, child: body));
  }
}

/// One choice by its name, filled dark while [selected].
class ChoicePill extends StatelessWidget {
  const ChoicePill({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.icon,
    this.dot,
  });

  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final IconData? icon;
  final Color? dot;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final ink = selected ? scheme.surface : scheme.onSurface;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? scheme.onSurface : c.panelAlt,
        shape: StadiumBorder(
          side: BorderSide(color: selected ? scheme.onSurface : c.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 38, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 6,
                children: [
                  if (dot case final d?) Dot(d, size: 9),
                  if (icon case final i?) Icon(i, size: 18, color: ink),
                  Flexible(
                    child: FitText(label, style: TextStyle(color: ink)),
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
