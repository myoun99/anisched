// The banded views: each month — or each year — a band of the same
// board, the next one under it.
part of 'chart.dart';

/// How the charts lay their days out: running on from today, or in
/// bands of a month or a year (유저 2026-11-30), each under the one
/// before. A device choice; main keeps it.
enum ChartSpan {
  running(Icons.view_timeline_outlined),
  month(Icons.calendar_view_month),
  year(Icons.calendar_today_outlined);

  const ChartSpan(this.icon);

  final IconData icon;

  String get label => switch (this) {
    running => S.viewRunning.t,
    month => S.viewMonths.t,
    year => S.viewYears.t,
  };

  /// What a band is called in 「지난 {x} n」.
  String get noun => switch (this) {
    year => S.yearNoun.t,
    _ => S.monthNoun.t,
  };
}

/// The span a device's old month-view flag stood for: months when on,
/// running days when off (the settings held only that flag before the
/// year view; a device that had the month view open still opens on it).
ChartSpan spanOfMonthFlag({required bool monthView}) =>
    monthView ? ChartSpan.month : ChartSpan.running;

/// The charts' span. The month and year views are bands ([PeriodStack]).
final chartSpan = ValueNotifier<ChartSpan>(ChartSpan.running);

/// The banded views' past bands (before this month or year) shown: shut
/// at first, under one 「지난 달 n」 / 「지난 해 n」 line (유저 2026-11-29);
/// one choice for both. A device choice; main keeps it.
final chartPastOpen = ValueNotifier<bool>(false);

/// The toolbar's pick of the span: three icons, the picked one filled,
/// the words their tooltips.
class ChartSpanPicker extends StatelessWidget {
  const ChartSpanPicker({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ChartSpan>(
    valueListenable: chartSpan,
    builder: (context, now, _) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        for (final s in ChartSpan.values)
          ToolbarButton(
            key: Key('chart-span-${s.name}'),
            label: s.label,
            icon: s.icon,
            selected: s == now,
            onTap: () => chartSpan.value = s,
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
ChartWindow bandWindow(ChartSpan span, DateTime d) =>
    span == ChartSpan.year ? yearWindow(d) : monthWindow(d);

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
    this.current,
  });

  final ChartSpan span;
  final DateTime first;
  final DateTime last;

  /// Today: the bands before its own fold away under one line
  /// ([chartPastOpen]); null shows every band.
  final DateTime? current;
  final Widget Function(BuildContext context, ChartWindow window) band;

  bool get _years => span == ChartSpan.year;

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
    return OwnScroll(
      builder: (controller) => Scrollbar(
        controller: controller,
        child: ListView.builder(
          key: Key(_years ? 'year-stack' : 'month-stack'),
          controller: controller,
          itemCount: count,
          itemBuilder: (context, i) {
            if (i < head) {
              return InkWell(
                key: const Key('period-past'),
                onTap: () => chartPastOpen.value = !open,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: line)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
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
            }
            final d = _plus(from, i - head);
            // No gap between bands: one line where one ends.
            return DecoratedBox(
              key: Key(
                _years ? 'year-${d.year}' : 'month-${d.year}-${d.month}',
              ),
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: line)),
              ),
              child: band(context, bandWindow(span, d)),
            );
          },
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
  final ChartSpan span;

  @override
  RulerRows get value =>
      (year: false, month: span == ChartSpan.year, weekday: base.value.weekday);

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
  final ChartSpan span;
  final ValueListenable<RulerRows> rows;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<RulerRows>(
    valueListenable: rows,
    builder: (context, r, _) => Padding(
      padding: const EdgeInsets.only(left: 10),
      child: Align(
        alignment: Alignment.centerLeft,
        child: FitText(
          span == ChartSpan.year
              ? '${start.year}'
              : [if (r.year) '${start.year}', monthName(start.month)].join(' '),
          key: Key(
            span == ChartSpan.year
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
