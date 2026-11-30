// The banded views: each month — or each year — a band of the same
// board, the next one under it.
part of 'chart.dart';

/// How the charts lay their days out ([ChartPeriod], the device's
/// choice): running on from today, or in bands of a month or a year
/// (유저 2026-11-30), each under the one before — here its icon and words.
extension ChartPeriodLook on ChartPeriod {
  IconData get icon => switch (this) {
    ChartPeriod.running => Icons.view_timeline_outlined,
    ChartPeriod.month => Icons.calendar_view_month,
    ChartPeriod.year => Icons.calendar_today_outlined,
  };

  String get label => switch (this) {
    ChartPeriod.running => S.viewRunning.t,
    ChartPeriod.month => S.viewMonths.t,
    ChartPeriod.year => S.viewYears.t,
  };

  /// What a band is called in 「지난 {x} n」.
  String get noun => this == ChartPeriod.year ? S.yearNoun.t : S.monthNoun.t;
}

/// The charts' span. The month and year views are bands ([PeriodStack]).
final chartPeriod = ValueNotifier<ChartPeriod>(ChartPeriod.running);

/// The banded views' past bands (before this month or year) shown: shut
/// at first, under one 「지난 달 n」 / 「지난 해 n」 line (유저 2026-11-29);
/// one choice for both. A device choice; main keeps it.
final chartPastOpen = ValueNotifier<bool>(false);

/// The toolbar's pick of the span: three icons, the picked one filled,
/// the words their tooltips.
class ChartPeriodPicker extends StatelessWidget {
  const ChartPeriodPicker({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ChartPeriod>(
    valueListenable: chartPeriod,
    builder: (context, now, _) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        for (final s in ChartPeriod.values)
          ToolbarButton(
            key: Key('chart-span-${s.name}'),
            label: s.label,
            icon: s.icon,
            selected: s == now,
            onTap: () => chartPeriod.value = s,
          ),
      ],
    ),
  );
}

/// The window of [month]'s days, 1st to last.
ChartWindow monthWindow(DateTime month) => ChartWindow(
  chartDay(DateTime(month.year, month.month)),
  DateUtils.getDaysInMonth(month.year, month.month),
);

/// The window of [year]'s days, Jan 1 to Dec 31.
ChartWindow yearWindow(DateTime year) => ChartWindow(
  chartDay(DateTime(year.year)),
  DateTime.utc(year.year + 1).difference(DateTime.utc(year.year)).inDays,
);

/// The band of [span] holding [d]: its month's or its year's window.
ChartWindow bandWindow(ChartPeriod span, DateTime d) =>
    span == ChartPeriod.year ? yearWindow(d) : monthWindow(d);

/// The bands of [span] from the one holding [first] to the one holding
/// [last] (inclusive), each built by [band] as a shrink-wrapped
/// [ChartBoard] for its window, stacked edge to edge with one line
/// between them and scrolled together; only the bands on screen are
/// built. The month view and the year view are this one widget.
class PeriodStack extends StatelessWidget {
  const PeriodStack({
    super.key,
    required this.span,
    required this.first,
    required this.last,
    required this.band,
    required this.labelWidth,
    this.current,
  });

  /// The bands' label column (the drag preview keeps off it).
  final double labelWidth;

  final ChartPeriod span;
  final DateTime first;
  final DateTime last;

  /// Today: the bands before its own fold away under one line
  /// ([chartPastOpen]); null shows every band.
  final DateTime? current;
  final Widget Function(BuildContext context, ChartWindow window) band;

  bool get _years => span == ChartPeriod.year;

  /// Bands from [a]'s to [b]'s.
  int _between(DateTime a, DateTime b) =>
      _years ? b.year - a.year : (b.year - a.year) * 12 + b.month - a.month;

  DateTime _start(DateTime d) =>
      _years ? DateTime(d.year) : DateTime(d.year, d.month);

  DateTime _plus(DateTime d, int n) =>
      _years ? DateTime(d.year + n) : DateTime(d.year, d.month + n);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: chartPastOpen,
    builder: (context, open, _) => _stack(context, open),
  );

  Widget _stack(BuildContext context, bool open) {
    final c = AppColors.of(context);
    final line = c.line;
    final now = current;
    final past = now == null ? 0 : _between(first, now).clamp(0, 1 << 20);
    // Shut, the list starts at this band; a line for the past ones first.
    final from = _start(past > 0 && !open ? now! : first);
    final bands = _between(from, last) + 1;
    final head = past > 0 ? 1 : 0;
    final count = head + (bands < 1 ? 1 : bands);
    final pastLine = InkWell(
      key: const Key('period-past'),
      onTap: () => chartPastOpen.value = !open,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: line)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            spacing: 6,
            children: [
              Icon(
                open ? Icons.expand_less : Icons.history,
                size: 16,
                color: c.muted,
              ),
              Text(
                S.pastN.f({'x': span.noun, 'n': past}),
                style: TextStyle(fontSize: 12, color: c.muted),
              ),
            ],
          ),
        ),
      ),
    );
    return _DragLayer(
      labelWidth: labelWidth,
      child: OwnScroll(
        builder: (controller) => Scrollbar(
          controller: controller,
          // Every band a sliver: only the rows in sight are built.
          child: CustomScrollView(
            key: Key(_years ? 'year-stack' : 'month-stack'),
            controller: controller,
            slivers: [
              if (head > 0) SliverToBoxAdapter(child: pastLine),
              for (var i = 0; i < count - head; i++)
                // No gap between bands: one line where one ends.
                DecoratedSliver(
                  key: Key(switch (_plus(from, i)) {
                    final d when _years => 'year-${d.year}',
                    final d => 'month-${d.year}-${d.month}',
                  }),
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: line)),
                  ),
                  sliver: band(context, bandWindow(span, _plus(from, i))),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A band's ruler rows: [base]'s weekdays, no year row — the band's
/// corner names it ([PeriodCorner]); a year band keeps the month row,
/// its months' names over their days.
class PeriodRuler implements ValueListenable<RulerRows> {
  const PeriodRuler(this.base, this.span);

  final ValueListenable<RulerRows> base;
  final ChartPeriod span;

  @override
  RulerRows get value => (
    year: false,
    month: span == ChartPeriod.year,
    weekday: base.value.weekday,
  );

  @override
  void addListener(VoidCallback listener) => base.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => base.removeListener(listener);
}

/// A band's corner, over its row names: 「2026 11月」 (the year when the
/// tab's ruler shows years) for a month, 「2026」 for a year.
class PeriodCorner extends StatelessWidget {
  const PeriodCorner({
    super.key,
    required this.start,
    required this.span,
    required this.rows,
  });

  final DateTime start;
  final ChartPeriod span;
  final ValueListenable<RulerRows> rows;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<RulerRows>(
    valueListenable: rows,
    builder: (context, r, _) => Padding(
      padding: const EdgeInsets.only(left: 10),
      child: Align(
        alignment: Alignment.centerLeft,
        child: FitText(
          span == ChartPeriod.year
              ? '${start.year}'
              : [if (r.year) '${start.year}', monthName(start.month)].join(' '),
          key: Key(
            span == ChartPeriod.year
                ? 'year-corner-${start.year}'
                : 'month-corner-${start.year}-${start.month}',
          ),
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
    ),
  );
}

/// The toolbar's ruler settings for [tab]: a small menu of the year,
/// month and weekday rows, each a switch; kept per tab on this device.
class RulerRowsButton extends StatelessWidget {
  const RulerRowsButton({super.key, required this.tab});

  final RulerTab tab;

  @override
  Widget build(BuildContext context) {
    final rows = rulerRows[tab]!;
    return ValueListenableBuilder<RulerRows>(
      valueListenable: rows,
      builder: (context, r, _) {
        Widget line(RulerRow row, IconData icon, String label, bool on) =>
            MenuItemButton(
              key: Key('ruler-row-${row.name}'),
              closeOnActivate: false,
              leadingIcon: Icon(icon, size: 18),
              trailingIcon: Switch(
                value: on,
                onChanged: (v) => rows.value = _with(r, row, v),
              ),
              onPressed: () => rows.value = _with(r, row, !on),
              child: Text(label),
            );
        return MenuAnchor(
          menuChildren: [
            line(
              RulerRow.year,
              Icons.event_note_outlined,
              S.rulerYear.t,
              r.year,
            ),
            line(
              RulerRow.month,
              Icons.calendar_month_outlined,
              S.rulerMonth.t,
              r.month,
            ),
            line(
              RulerRow.weekday,
              Icons.view_week_outlined,
              S.rulerWeekday.t,
              r.weekday,
            ),
          ],
          builder: (context, menu, _) => ToolbarButton(
            key: const Key('ruler-rows'),
            label: S.rulerRows.t,
            icon: Icons.tune,
            selected: menu.isOpen,
            onTap: () => menu.isOpen ? menu.close() : menu.open(),
          ),
        );
      },
    );
  }

  static RulerRows _with(RulerRows r, RulerRow row, bool on) => (
    year: row == RulerRow.year ? on : r.year,
    month: row == RulerRow.month ? on : r.month,
    weekday: row == RulerRow.weekday ? on : r.weekday,
  );
}
