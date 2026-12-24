/// The days a chart shows: the window, the shared view (scroll and zoom), and
/// the listenables the boards follow.
library;

import 'package:flutter/foundation.dart';

import '../core/size_class.dart';
import '../services/device_settings.dart';
import '../models/work_day.dart';

/// The days a chart draws: [days] columns from [start], of which [shown]
/// fit the width at once. A running window draws one spare column past
/// the right edge, so a part-day scroll slides it in ([DaySlide]).
@immutable
class ChartWindow {
  const ChartWindow(this.start, this.days, {int? shown, double share = 1})
    : shown = shown ?? days,
      across = (shown ?? days) * share;

  /// Today placed about a third in from the left, scrolled by [shift]
  /// whole days; [days] columns (zoom), or a count by size when null.
  factory ChartWindow.around(
    DateTime now,
    SizeClass size, {
    int shift = 0,
    int? days,
  }) {
    final n =
        days ??
        switch (size) {
          // Counts the 「보기」 window names: a month, two weeks.
          SizeClass.wide || SizeClass.medium => 31,
          SizeClass.narrow => 14,
        };
    final before = _before(n);
    final today = chartDay(now);
    return ChartWindow(today.add(Duration(days: shift - before)), n);
  }

  /// Days of [n] in view that lie before today, unscrolled.
  static int _before(int n) => (n * 0.3).round();

  /// The window for the shared [view] at [size]: its whole days, plus
  /// the spare column the part day slides in; [share] of them in sight
  /// (a card open over the rest).
  factory ChartWindow.of(
    DateTime now,
    SizeClass size,
    ChartView view, {
    double share = 1,
  }) {
    final w = ChartWindow.around(
      now,
      size,
      shift: view.shift.floor(),
      days: view.days,
    );
    return ChartWindow(w.start, w.days + 1, shown: w.days, share: share);
  }

  final DateTime start;
  final int days;

  /// Columns across the chart's whole width (the zoom); [days] may hold a
  /// spare one.
  final int shown;

  /// Columns in sight: [shown], or the share a card open beside the chart
  /// leaves of them. The card takes days, never the width of one.
  final double across;

  /// The same days with only [share] of them in sight.
  ChartWindow seen(double share) =>
      ChartWindow(start, days, shown: shown, share: share);

  /// Column of the date [day] (may fall outside 0..days-1).
  int indexOf(DateTime day) => dateOf(day).difference(start).inDays;

  /// A bar over the dates [from] to [to] shows in this window.
  bool meets(DateTime from, DateTime to) =>
      indexOf(to) >= 0 && indexOf(from) < days;

  DateTime dayAt(int i) => start.add(Duration(days: i));

  @override
  bool operator ==(Object other) =>
      other is ChartWindow &&
      other.start == start &&
      other.days == days &&
      other.shown == shown &&
      other.across == across;

  @override
  int get hashCode => Object.hash(start, days, shown, across);
}

/// Where the date area is scrolled to and how far it is zoomed, shared by
/// the timeline and the work view and kept while the app runs.
@immutable
class ChartView {
  const ChartView({this.shift = 0, this.days});

  /// Days scrolled from the default position (negative = the past),
  /// part days included: a drag moves it by the pixel.
  final double shift;

  /// The part of a day past [shift]'s whole days, 0 ≤ slide < 1.
  double get slide => shift - shift.floor();

  /// Days shown; null = the default for the screen size.
  final int? days;

  // Out to a year (유저 2026-11-29): the ruler thins its labels as the
  // days narrow ([DayLabels]).
  static const zoomSteps = [
    7, 10, 14, 21, 28, 35, 49, 70, 105, 140, 182, 273, 365, //
  ];
  static const minDays = 7;
  static const maxDays = 365;

  ChartView scrolled(double by) => ChartView(shift: shift + by, days: days);

  ChartView zoomed(int toDays) =>
      ChartView(shift: shift, days: toDays.clamp(minDays, maxDays));

  /// Scrolled just enough to have [from] to [to] in view (its start, when
  /// it is longer than the view).
  ChartView bringing(
    DateTime from,
    DateTime to, {
    required DateTime now,
    required SizeClass size,
    double share = 1,
  }) {
    final w = ChartWindow.of(now, size, this, share: share);
    final (a, b) = (w.indexOf(from), w.indexOf(to));
    final seen = w.across.floor();
    if (a >= 0 && b < seen) return this;
    final by = a < 0 || b - a >= seen ? a : b - seen + 1;
    return ChartView(shift: (shift + by).floorToDouble(), days: days);
  }

  /// [toDays] in view in place of [current], the day under [at] (0 the
  /// left edge, 1 the right: the fingers, the pointer) staying there.
  ChartView zoomedAt(int toDays, {required int current, required double at}) {
    final to = toDays.clamp(minDays, maxDays);
    final by =
        at * (current - to) +
        ChartWindow._before(to) -
        ChartWindow._before(current);
    return ChartView(shift: shift + by, days: to);
  }

  /// One step in (fewer days) or out (more), from [current] days.
  ChartView stepped(int current, {required bool zoomIn, double? at}) {
    const steps = zoomSteps;
    final next = zoomIn
        ? steps.lastWhere((d) => d < current, orElse: () => steps.first)
        : steps.firstWhere((d) => d > current, orElse: () => steps.last);
    return at == null ? zoomed(next) : zoomedAt(next, current: current, at: at);
  }
}

/// The shared scroll and zoom of the date area.
final chartView = ValueNotifier<ChartView>(const ChartView());

/// Asks for days to be brought into sight ([RunningWindow] knows how many
/// of its own are).
class ChartSight extends ChangeNotifier {
  (DateTime, DateTime)? _days;

  void bring(DateTime from, DateTime to) {
    _days = (from, to);
    notifyListeners();
  }
}

final chartSight = ChartSight();

/// The charts' span. The month and year views are bands ([PeriodStack]).
final chartPeriod = ValueNotifier<ChartPeriod>(ChartPeriod.running);

/// The banded views' past bands (before this month or year) shown: shut
/// at first, under one 「지난 달 n」 / 「지난 해 n」 line (유저 2026-11-29);
/// one choice for both. A device choice; main keeps it.
final chartPastOpen = ValueNotifier<bool>(false);

/// Which rows the charts' ruler shows, the same in both (this device's;
/// the main file keeps them in DeviceSettings). The day numbers and the
/// events' line always show.
final rulerRows = ValueNotifier<RulerRows>(defaultRulerRows);

/// The running view's days: [chartView] over today at a size, as one
/// listenable a [ChartBoard]'s date parts follow (the views no longer
/// rebuild for a scroll or a zoom). It changes only when a whole day
/// comes or goes; the part day in between is [slide], which repaints
/// the date areas and rebuilds nothing.
class RunningWindow extends ChangeNotifier
    implements ValueListenable<ChartWindow> {
  RunningWindow(this._now, this._size) {
    chartView.addListener(_moved);
    chartSight.addListener(_bring);
    _value = _compute();
    slide.value = chartView.value.slide;
    shown.value = _value.shown;
  }

  /// The columns across the width: changes with a zoom only (what the
  /// viewport follows).
  final shown = ValueNotifier<int>(0);

  /// The part of a day scrolled past the window's start, 0 ≤ slide < 1.
  final slide = ValueNotifier<double>(0);

  DateTime _now;
  SizeClass _size;
  double _share = 1;
  late ChartWindow _value;

  ChartWindow _compute() =>
      ChartWindow.of(_now, _size, chartView.value, share: _share);

  void _bring() {
    if (chartSight._days case (final from, final to)?) {
      chartView.value = chartView.value.bringing(
        from,
        to,
        now: _now,
        size: _size,
        share: _share,
      );
    }
  }

  @override
  ChartWindow get value => _value;

  void _moved() {
    slide.value = chartView.value.slide;
    final next = _compute();
    if (next == _value) return;
    _value = next;
    shown.value = next.shown;
    notifyListeners();
  }

  /// Today, the screen size, or how much of the days an open card leaves
  /// in sight changed (the view's own rebuild).
  void update(DateTime now, SizeClass size, {double share = 1}) {
    _now = now;
    _size = size;
    _share = share;
    _moved();
  }

  @override
  void dispose() {
    chartView.removeListener(_moved);
    chartSight.removeListener(_bring);
    slide.dispose();
    shown.dispose();
    super.dispose();
  }
}

/// A window that never moves: one month of the month view.
@immutable
class FixedWindow implements ValueListenable<ChartWindow> {
  const FixedWindow(this.value, {this.slide});

  @override
  final ChartWindow value;

  /// The days scrolled past its start: an open card leaves it less than
  /// its whole width. Null: all of it in sight.
  final ValueListenable<double>? slide;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  bool operator ==(Object other) =>
      other is FixedWindow && other.value == value && other.slide == slide;

  @override
  int get hashCode => Object.hash(value, slide);
}

/// The day of a chart the instant [t] falls on. A chart deals in dates
/// alone (UTC midnights: day differences are exact): an instant goes
/// through here once, on its way in, and a date never does — taken
/// through the time zone it would slip a day west of Greenwich.
DateTime chartDay(DateTime t) => calendarDay(t);

/// The card opened in a chart, by its key; null: none.
class OpenCard extends ValueNotifier<String?> {
  OpenCard() : super(null);

  void close() => value = null;

  /// Opens [key], or closes it if it is the open one.
  void toggle(String key) => value = value == key ? null : key;
}
