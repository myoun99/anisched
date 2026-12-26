// What the days look like: numbered stretches, days off and holidays, the
// background, today and the date ruler.
part of 'chart.dart';

/// The one rule of the grey bands: the [index]th stretch (of days, a
/// month, a year) is banded when odd — the days' columns, the ruler's
/// month and year cells alike.
bool chartBand(int index) => index.isOdd;

/// Which day columns carry a number (and, under it, a weekday) and how
/// the stripes run. One ladder, as Anicel's frame ruler: every [step]th
/// day counted from each month's 1st (1, 3, 5 … · 1, 5, 9 … · 1, 9, 17,
/// 25 · 1, 17 · the 1st alone), each rung twice the one before, the
/// densest whose label keeps its real width. Anchored to the calendar, so
/// scrolling never moves which days are numbered. A month's last number
/// too close to the next 1st to fit gives way to it.
@immutable
class DayLabels {
  DayLabels(this.window, this.dayWidth, double labelWidth)
    : need = labelWidth,
      step = ladder.firstWhere(
        (k) => numberFits(labelWidth, dayWidth * k),
        orElse: () => ladder.last,
      );

  /// The rungs: days between numbers within a month. The last is longer
  /// than any month — the 1st alone.
  static const ladder = [1, 2, 4, 8, 16, 32];

  final ChartWindow window;
  final double dayWidth;

  /// Pixels the widest label (number or weekday) takes unsqueezed.
  final double need;
  final int step;

  static int _daysIn(int year, int month) =>
      DateTime.utc(year, month + 1, 0).day;

  /// The last day of a month [days] long that carries a number.
  int _last(int days) {
    final last = 1 + (days - 1) ~/ step * step;
    // Too close to the next 1st: the 1st wins.
    return last == 1 || numberFits(need, dayWidth * (days - last + 1))
        ? last
        : last - step;
  }

  /// Numbers in a month [days] long.
  int _count(int days) => (_last(days) - 1) ~/ step + 1;

  /// Stretches (one per number) before [year]-[month], counted from
  /// 1970 — their parity is all the bands need.
  int _before(int year, int month) {
    var n = 0;
    final at = year * 12 + month - 1;
    const from = 1970 * 12;
    for (var m = from; m < at; m++) {
      n += _count(_daysIn(m ~/ 12, m % 12 + 1));
    }
    for (var m = at; m < from; m++) {
      n -= _count(_daysIn(m ~/ 12, m % 12 + 1));
    }
    return n;
  }

  final Map<int, int> _bases = {};

  /// The index (from 1970) of the stretch [d] lies in.
  int _stretch(DateTime d) {
    final base = _bases[d.year * 12 + d.month] ??= _before(d.year, d.month);
    final k = (d.day - 1) ~/ step;
    final last = (_last(_daysIn(d.year, d.month)) - 1) ~/ step;
    return base + (k < last ? k : last);
  }

  bool _numbered(DateTime d) =>
      (d.day - 1) % step == 0 && d.day <= _last(_daysIn(d.year, d.month));

  /// Whether the [i]th day carries a number (and a weekday).
  bool labelled(int i) => _numbered(window.dayAt(i));

  /// Alternate stripes, Excel-like: one per numbered stretch, neighbours
  /// always unlike (across a month's end too).
  bool shaded(int i) => chartBand(_stretch(window.dayAt(i)));

  @override
  bool operator ==(Object other) =>
      other is DayLabels &&
      other.window == window &&
      other.dayWidth == dayWidth &&
      other.need == need;

  @override
  int get hashCode => Object.hash(window, dayWidth, need);
}

/// Whether a day's number (or a weekday's letter) [width] wide fits a
/// cell [room] wide under the app's fitting rule ([fitWord]: letter gaps
/// first, then down to 70% wide). Only when it does not are days stepped
/// over — never for zoom alone. The one test every day label goes by.
bool numberFits(double width, double room) =>
    !fitWord(width: width, gaps: 1, room: room).cut;

/// How wide a day's label is drawn, the one width [DayLabels] steps by:
/// the widest two digits at the header's size, or with [weekdays] the
/// widest weekday's name if wider — numbers and weekdays share one rung.
double chartLabelWidth(BuildContext context, {required bool weekdays}) {
  final style = DefaultTextStyle.of(context).style;
  double width(String s, double size) => (TextPainter(
    text: TextSpan(
      text: s,
      style: style.copyWith(fontSize: size),
    ),
    textDirection: TextDirection.ltr,
  )..layout()).width;
  var w = width('30', 11);
  if (weekdays) {
    for (final n in weekdayNames(appLang.value)) {
      final x = width(n, 10);
      if (x > w) w = x;
    }
  }
  return w;
}

/// Marked days' colours: their numbers, and (faintly) their columns —
/// one colour for every kind of day off (the user's rule).
Map<DayKind, Color> dayMarkColors(BuildContext context) {
  final c = AppColors.of(context);
  return {
    DayKind.rest: c.restDay,
    DayKind.off: c.restDay,
    DayKind.holiday: c.restDay,
  };
}

/// The bands' grey: barely there, enough to count days by.
Color chartStripe(BuildContext context) {
  final c = AppColors.of(context);
  return Color.lerp(c.panel, c.line, 0.14)!;
}

/// The grid's lines, a sheet's (Google Sheets'): a grey of its own that
/// shows on every ground — panel, bands, days off, today — in the
/// ruler and the body alike.
Color chartGrid(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF41464F)
    : const Color(0xFFD3D6DC);

/// [grid] for days [dw] wide: every line is drawn, however narrow the
/// days; under [ChartHeader.fullGridDay] it only grows fainter, so a
/// zoomed-out chart does not turn grey.
Color gridFor(Color grid, double dw) => dw >= ChartHeader.fullGridDay
    ? grid
    // Days a few pixels wide (zoomed out to months): no day lines at all,
    // they would only stripe the chart.
    : dw < ChartHeader.noGridDay
    ? grid.withValues(alpha: 0)
    : grid.withValues(
        alpha: grid.a * (0.35 + 0.65 * dw / ChartHeader.fullGridDay),
      );

/// A line at the left edge of every day of [window], [dw] wide, from
/// [top] to [bottom]: the grid's columns, in the ruler and the body.
void paintDayLines(
  Canvas canvas,
  ChartWindow window,
  double dw,
  double top,
  double bottom,
  Color grid,
) {
  final line = Paint()
    ..color = gridFor(grid, dw)
    ..strokeWidth = 1;
  // Where the day lines fade (zoomed out, a year's band), each month's
  // first day keeps a full line: the months stand apart.
  final month = dw < ChartHeader.fullGridDay
      ? (Paint()
          ..color = grid
          ..strokeWidth = 1)
      : null;
  for (var i = 0; i <= window.days; i++) {
    final x = (i * dw).roundToDouble() + 0.5;
    final first = month != null && window.dayAt(i).day == 1;
    if (!first && line.color.a == 0) continue;
    canvas.drawLine(Offset(x, top), Offset(x, bottom), first ? month : line);
  }
}

/// A marked day's column colour: its mark washed into the panel, opaque —
/// the same whether or not the day falls on a band.
Map<DayKind, Color> chartDayFills(BuildContext context) {
  final panel = AppColors.of(context).panel;
  final alpha = chartMarkAlpha(context);
  return {
    for (final e in dayMarkColors(context).entries)
      e.key: Color.alphaBlend(e.value.withValues(alpha: alpha), panel),
  };
}

/// A ruler day's number and weekday colour: today's red; a Sunday's
/// red always, over any day-off colour (유저 2026-11-29 — its column wash
/// stays); another marked day's its mark; the rest muted.
Color dayLabelInk(
  DateTime day, {
  required bool today,
  required DayKind kind,
  required Map<DayKind, Color> marks,
  required Color muted,
  required Color red,
}) {
  if (today || day.weekday == DateTime.sunday) return red;
  return marks[kind] ?? muted;
}

/// How strongly a marked day's colour washes its column.
double chartMarkAlpha(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? 0.13 : 0.075;

/// The coats today's column is painted with over everything in it, as a
/// playhead (유저 2026-12-26: 「곱하기로 해서 제일 위층」): multiplied, so
/// words and lines under it stay as dark as they are. A dark ground has
/// nothing to multiply; a dark theme (whose bars are as light, so the red
/// is the same) screens a little red on it as well,
/// which its light bars hardly take.
List<Paint> chartTodayCoats(BuildContext context) {
  Color over(Color ground, Color red, double alpha) =>
      Color.alphaBlend(red.withValues(alpha: alpha), ground);
  return [
    Paint()
      ..blendMode = BlendMode.multiply
      ..color = over(Colors.white, AppColors.light.retake, 0.15),
    if (Theme.of(context).brightness == Brightness.dark)
      Paint()
        ..blendMode = BlendMode.screen
        ..color = over(Colors.black, Theme.of(context).colorScheme.error, 0.16),
  ];
}

/// The background layer: rest-day shading and, when days are wide enough,
/// faint day lines. Changes only with the window, rest days or theme.
class _BackgroundPainter extends CustomPainter {
  _BackgroundPainter({
    required this.window,
    required this.days,
    required this.stripe,
    required this.wash,
    required this.labelWidth,
  }) : super(repaint: window);

  /// Followed by paint alone: a scroll of the days rebuilds nothing.
  final ValueListenable<ChartWindow> window;
  final ChartDays days;

  /// Every other numbered stretch (Excel-like bands).
  final Color stripe;

  /// Marked days' fills (opaque: in place of the band, not over it).
  final Map<DayKind, Color> wash;
  final double labelWidth;

  @override
  void paint(Canvas canvas, Size size) {
    ChartPaints.background++;
    final window = this.window.value;
    final dw = size.width / window.days;
    final labels = DayLabels(window, dw, labelWidth);
    final band = Paint()..color = stripe;
    for (var i = 0; i < window.days; i++) {
      final r = Rect.fromLTWH(i * dw, 0, dw, size.height);
      // One colour a day, never two over each other: a day off's own,
      // else the band's on every other stretch.
      if (wash[days.kindOf(window.dayAt(i))] case final w?) {
        canvas.drawRect(r, Paint()..color = w);
      } else if (labels.shaded(i)) {
        canvas.drawRect(r, band);
      }
    }
  }

  @override
  bool shouldRepaint(_BackgroundPainter old) =>
      old.window != window ||
      old.stripe != stripe ||
      !mapEquals(old.wash, wash) ||
      old.labelWidth != labelWidth ||
      old.days != days;
}

/// The body's grid columns: a line at every day's edge.
class _ColumnsPainter extends CustomPainter {
  _ColumnsPainter({required this.window, required this.grid})
    : super(repaint: window);

  final ValueListenable<ChartWindow> window;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) => paintDayLines(
    canvas,
    window.value,
    size.width / window.value.days,
    0,
    size.height,
    grid,
  );

  @override
  bool shouldRepaint(_ColumnsPainter old) =>
      old.window != window || old.grid != grid;
}

/// The today layer: today's whole column on the same day grid as the
/// bars, over them ([chartTodayCoats]).
class _TodayPainter extends CustomPainter {
  _TodayPainter({
    required this.window,
    required this.today,
    required this.coats,
  }) : super(repaint: window);

  final ValueListenable<ChartWindow> window;
  final DateTime today;
  final List<Paint> coats;

  @override
  void paint(Canvas canvas, Size size) {
    ChartPaints.today++;
    final window = this.window.value;
    final today = window.indexOf(chartDay(this.today));
    if (today < 0 || today >= window.days) return;
    final dw = size.width / window.days;
    final column = Rect.fromLTWH(today * dw, 0, dw, size.height);
    for (final coat in coats) {
      canvas.drawRect(column, coat);
    }
  }

  @override
  bool shouldRepaint(_TodayPainter old) =>
      old.window != window ||
      old.today != today ||
      old.coats.length != coats.length ||
      old.coats.first.color != coats.first.color;
}

/// [_TodayPainter] as a layer: over a strip's ground in the ruler, over
/// the bars in the body. It takes no press.
class _TodayLayer extends StatelessWidget {
  const _TodayLayer({super.key, required this.window, required this.today});

  final ValueListenable<ChartWindow> window;
  final DateTime today;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _TodayPainter(
          window: window,
          today: today,
          coats: chartTodayCoats(context),
        ),
      ),
    ),
  );
}

/// The ground of one strip of days (header or body): the background and
/// the grid's columns, each behind its own repaint boundary.
class _DayLayers extends StatelessWidget {
  const _DayLayers({
    required this.window,
    required this.days,
    required this.weekdays,
    this.columns = false,
  });

  /// Whether the ruler shows weekdays: they share the numbers' rung, so
  /// the stripes follow it too.
  final bool weekdays;

  /// The grid's line at each day's edge, over the grounds (the board's
  /// body; the ruler draws its own).
  final bool columns;

  final ValueListenable<ChartWindow> window;
  final ChartDays days;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _BackgroundPainter(
              window: window,
              days: days,
              stripe: chartStripe(context),
              wash: chartDayFills(context),
              labelWidth: chartLabelWidth(context, weekdays: weekdays),
            ),
          ),
        ),
        // The grid's columns on top of every ground, under the bars.
        if (columns)
          RepaintBoundary(
            child: CustomPaint(
              painter: _ColumnsPainter(
                window: window,
                grid: chartGrid(context),
              ),
            ),
          ),
      ],
    );
  }
}

/// The date ruler, top to bottom: the year and the month (each a merged
/// cell on plain ground, its name centred in the cell), the day
/// numbers, the weekdays, then holidays' and events' names. Year, month
/// and weekday rows show as [rows] says.
class ChartHeader extends StatelessWidget {
  const ChartHeader({
    super.key,
    required this.window,
    required this.today,
    this.days = const ChartDays(),
    this.rows = defaultRulerRows,
    this.onDayTap,
    this.onEvent,
    this.mark,
  });

  /// A day named in red on the last line, by its end ([ChartMark]).
  final ChartMark? mark;

  final ChartWindow window;
  final DateTime today;
  final ChartDays days;
  final RulerRows rows;

  /// A tap on a day of the ruler: a new event of no episode there
  /// (a day off, a note); null leaves the ruler read-only.
  final ValueChanged<DateTime>? onDayTap;

  /// A ruler event tapped: edit or remove it.
  final ValueChanged<EventRow>? onEvent;

  static const spanRow = 15.0;
  static const dateRow = 17.0;
  static const weekdayRow = 14.0;
  static const noteRow = 16.0;

  /// The ruler's first row starts this far down.
  static const top = 2.0;

  /// Days narrower than this draw their grid lines fainter ([gridFor]).
  static const fullGridDay = 8.0;

  /// Days narrower than this draw no lines ([gridFor]).
  static const noGridDay = 4.0;

  /// Where each row starts, and the whole height, for [rows].
  static ({
    double year,
    double month,
    double date,
    double weekday,
    double note,
    double height,
  })
  layout(RulerRows rows) {
    var y = top;
    final year = y;
    if (rows.year) y += spanRow;
    final month = y;
    if (rows.month) y += spanRow;
    final date = y;
    y += dateRow;
    final weekday = y;
    if (rows.weekday) y += weekdayRow;
    final note = y;
    y += noteRow;
    return (
      year: year,
      month: month,
      date: date,
      weekday: weekday,
      note: note,
      height: y,
    );
  }

  static const _flagStyle = TextStyle(
    fontSize: 10.5,
    height: 1,
    fontWeight: FontWeight.w700,
  );

  /// [mark]'s words against its line, before it or after it, on the line
  /// of the names — or, where a holiday or an event has that one on both
  /// sides, beside the month's name. Null: its day is out of sight.
  Widget? _flag(BuildContext context, double width, double slide) {
    final m = mark;
    if (m == null) return null;
    final dw = width / window.days;
    final x = (window.indexOf(m.day) + 1) * dw;
    if (x <= 0 || x > width) return null;
    final scheme = Theme.of(context).colorScheme;
    final wide = widestText(context, [m.text], _flagStyle) + 12;
    final lo = slide * dw;
    final hi = lo + window.across * dw;
    final at = layout(rows);
    final names = [
      for (final i in _noteDays(window, days, dw))
        (i * dw, i * dw + (dw > 56.0 ? dw : 56.0)),
    ];
    final months = [
      if (rows.month)
        for (final cell in spanCells(
          window,
          (d) => DateTime(d.year, d.month),
          (d) => DateTime(d.year, d.month + 1),
        ))
          if (widestText(context, [
                monthName(cell.day.month, appLang.value),
              ], const TextStyle(fontSize: 11, fontWeight: FontWeight.w700))
              case final w)
            if (spanLabelX(cell.from * dw, cell.to * dw, w, lo, hi)
                case final left)
              (left, left + w),
    ];
    final (:left, :up) = flagPlace(
      x: x,
      width: wide,
      lo: lo,
      hi: hi,
      names: names,
      months: rows.month ? months : null,
    );
    return Positioned(
      key: const Key('chart-mark-flag'),
      left: left,
      width: wide,
      top: up ? at.month : at.note,
      height: up ? spanRow : noteRow,
      child: IgnorePointer(
        child: ColoredBox(
          color: scheme.error,
          child: Center(
            child: Text(
              m.text,
              maxLines: 1,
              softWrap: false,
              style: _flagStyle.copyWith(color: scheme.onError),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final style = DefaultTextStyle.of(context).style;
    final at = layout(rows);
    final slide = context.getInheritedWidgetOfExactType<_SlideScope>()?.slide;
    final still = FixedWindow(window);
    return SizedBox(
      height: at.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _DayLayers(window: still, days: days, weekdays: rows.weekday),
          _TodayLayer(window: still, today: today),
          RepaintBoundary(
            child: CustomPaint(
              painter: _HeaderPainter(
                window: window,
                today: window.indexOf(chartDay(today)),
                days: days,
                marks: dayMarkColors(context),
                muted: c.muted,
                red: Theme.of(context).colorScheme.error,
                style: style,
                lang: appLang.value,
                labelWidth: chartLabelWidth(context, weekdays: rows.weekday),
                dateTop: at.date,
                noteTop: at.note,
                grid: chartGrid(context),
                weekdayTop: rows.weekday ? at.weekday : null,
              ),
            ),
          ),
          if (rows.year || rows.month)
            RepaintBoundary(
              child: CustomPaint(
                painter: _SpanPainter(
                  window: window,
                  slide: slide,
                  ink: style.color ?? c.muted,
                  panel: c.panel,
                  band: chartStripe(context),
                  grid: chartGrid(context),
                  style: style,
                  lang: appLang.value,
                  yearTop: rows.year ? at.year : null,
                  monthTop: rows.month ? at.month : null,
                ),
              ),
            ),
          // The ruler's tap, and its names: a holiday's, the
          // events' titles — small, on the last line.
          LayoutBuilder(
            builder: (context, box) {
              final dw = box.maxWidth / window.days;
              return Stack(
                children: [
                  if (onDayTap case final press?)
                    Positioned.fill(
                      child: GestureDetector(
                        key: const Key('ruler-press'),
                        behavior: HitTestBehavior.translucent,
                        // A tap: the ruler has no other (유저 2026-11-30).
                        onTapUp: (d) {
                          final i = (d.localPosition.dx / dw).floor();
                          press(window.dayAt(i.clamp(0, window.days - 1)));
                        },
                      ),
                    ),
                  // A note where the one before it has room to end:
                  // zoomed far out, the rest give way (a tap on
                  // the day still finds them).
                  for (final i in _noteDays(window, days, dw))
                    if (_RulerNote.of(days, window.dayAt(i)) case final n?)
                      Positioned(
                        left: i * dw,
                        width: (dw > 56.0 ? dw : 56.0).clamp(
                          0.0,
                          box.maxWidth - i * dw,
                        ),
                        top: at.note,
                        height: noteRow,
                        child: _RulerNote(
                          key: Key('ruler-$i'),
                          note: n,
                          // A day off's words in its colour; a note muted.
                          color:
                              n.holiday != null || n.events.any((e) => e.rest)
                              ? c.restDay
                              : c.muted,
                          onEvent: onEvent,
                        ),
                      ),
                  ?_flag(context, box.maxWidth, slide?.value ?? 0),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Where a flag of [width] goes by its line at [x]: before it or after it
/// on the names' line ([up] false), or on the months', the first of these
/// in sight ([lo] to [hi]) that lies over nothing written there; none
/// free: over the least important, a name's end.
@visibleForTesting
({double left, bool up}) flagPlace({
  required double x,
  required double width,
  required double lo,
  required double hi,
  required List<(double, double)> names,
  required List<(double, double)>? months,
}) {
  final before = x - width;
  final after = x - 2;
  bool inSight(double l) => l >= lo && l + width <= hi;
  bool free(double l, List<(double, double)> taken) =>
      inSight(l) && !taken.any((t) => t.$1 < l + width && l < t.$2);
  for (final (up, taken) in [(false, names), (true, months)]) {
    if (taken == null) continue;
    for (final l in [before, after]) {
      if (free(l, taken)) return (left: l, up: up);
    }
  }
  return (left: inSight(before) ? before : after, up: months != null);
}

/// The days whose ruler note shows: each note takes at least 56 pixels,
/// and one that would start inside the one before it waits its turn.
List<int> _noteDays(ChartWindow window, ChartDays days, double dw) {
  final out = <int>[];
  var free = double.negativeInfinity;
  for (var i = 0; i < window.days; i++) {
    if (_RulerNote.of(days, window.dayAt(i)) == null) continue;
    if (i * dw < free) continue;
    out.add(i);
    free = i * dw + (dw > 56.0 ? dw : 56.0);
  }
  return out;
}

/// The ruler's year and month rows as a spreadsheet's merged cells: each
/// year (month) one cell — no day-off colour or day lines inside, every
/// other cell banded like the days' columns ([chartBand]), no line between
/// cells — its name centred in the whole cell, or, when that centre is out
/// of sight, held at the cell's visible end so it always shows. Its own
/// layer: a slide repaints it alone.
class _SpanPainter extends CustomPainter {
  _SpanPainter({
    required this.window,
    this.slide,
    required this.ink,
    required this.panel,
    required this.band,
    required this.style,
    required this.lang,
    required this.grid,
    this.yearTop,
    this.monthTop,
  }) : super(repaint: slide);

  /// A merged cell's edges and each row's bottom, as the ruler's grid.
  final Color grid;

  final ChartWindow window;

  /// The days' slide (part of a column): where the visible part starts.
  final ValueListenable<double>? slide;
  final Color ink;

  /// A cell's ground: [band] on every other one ([chartBand]), else
  /// [panel] — no day-off colour, no day lines, no line between cells.
  final Color panel;
  final Color band;
  final TextStyle style;
  final Lang lang;

  /// Each row's top; null hides it.
  final double? yearTop;
  final double? monthTop;

  @override
  void paint(Canvas canvas, Size size) {
    final dw = size.width / window.days;
    final lo = (slide?.value ?? 0) * dw;
    final hi = lo + window.across * dw;
    final ground = Paint()..color = panel;
    final banded = Paint()..color = band;
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;
    void row(
      double top,
      DateTime Function(DateTime d) first,
      DateTime Function(DateTime d) next,
      int Function(DateTime d) index,
      String Function(DateTime d) name, [
      String Function(DateTime d)? short,
    ]) {
      const h = ChartHeader.spanRow;
      TextPainter label(String text) => TextPainter(
        text: TextSpan(
          text: text,
          style: style.copyWith(
            fontSize: 11,
            color: ink,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      for (final cell in spanCells(window, first, next)) {
        final x0 = cell.from * dw;
        final x1 = cell.to * dw;
        if (chartBand(index(cell.day))) {
          canvas.drawRect(Rect.fromLTRB(x0, top, x1, top + h), banded);
        }
        // Only a merged cell's edges, not its days'.
        final edge = x0.roundToDouble() + 0.5;
        canvas.drawLine(Offset(edge, top), Offset(edge, top + h), line);
        var t = label(name(cell.day));
        // A cell too narrow for its name (a year's band on a
        // phone) takes the short one: 「11」 for 「11월」.
        if (short != null && t.width > x1 - x0 - 2) {
          t.dispose();
          t = label(short(cell.day));
        }
        // Never drawn past its own cell.
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(x0, top, x1, top + h));
        t.paint(canvas, Offset(spanLabelX(x0, x1, t.width, lo, hi), top));
        canvas.restore();
        t.dispose();
      }
      for (final y in [top, top + h]) {
        final at = y.roundToDouble() + 0.5;
        canvas.drawLine(Offset(0, at), Offset(size.width, at), line);
      }
    }

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    // Plain ground from the ruler's top edge down through these rows.
    final bottom = (monthTop ?? yearTop!) + ChartHeader.spanRow;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, bottom), ground);
    if (yearTop case final y?) {
      row(
        y,
        (d) => DateTime(d.year),
        (d) => DateTime(d.year + 1),
        (d) => d.year,
        (d) => '${d.year}',
      );
    }
    if (monthTop case final y?) {
      row(
        y,
        (d) => DateTime(d.year, d.month),
        (d) => DateTime(d.year, d.month + 1),
        (d) => d.year * 12 + d.month,
        (d) => monthName(d.month, lang),
        (d) => '${d.month}',
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SpanPainter old) =>
      old.window != window ||
      old.slide != slide ||
      old.ink != ink ||
      old.panel != panel ||
      old.band != band ||
      old.grid != grid ||
      old.lang != lang ||
      old.yearTop != yearTop ||
      old.monthTop != monthTop;
}

/// Where a merged cell's name of [width] starts, the cell running from
/// [x0] to [x1] and the days in sight from [lo] to [hi]: centred in the
/// cell, but never cut by the edge of sight — held whole against the
/// cell's visible end instead (and never past the cell's own edges).
double spanLabelX(double x0, double x1, double width, double lo, double hi) {
  const pad = 2.0;
  // The part of the cell in sight; the name stays whole within it.
  final from = (x0 > lo ? x0 : lo) + pad;
  final to = (x1 < hi ? x1 : hi) - pad - width;
  final x = (x0 + x1 - width) / 2;
  if (to < from) return x0 + pad < from ? from : x0 + pad;
  return x < from ? from : (x > to ? to : x);
}

/// The merged cells of a year or month row over [window]: for each year
/// (month) with a day in it, its whole stretch in columns — [first] and
/// [next] give its first day and the one after — reaching past the
/// window's edges when it does, and a day in it to name it by.
List<({double from, double to, DateTime day})> spanCells(
  ChartWindow window,
  DateTime Function(DateTime d) first,
  DateTime Function(DateTime d) next,
) => [
  for (
    var d = first(window.start);
    window.indexOf(d) < window.days;
    d = next(d)
  )
    (
      from: window.indexOf(d).toDouble(),
      to: window.indexOf(next(d)).toDouble(),
      day: d,
    ),
];

/// What the ruler says on a day: a holiday's name, the day's events.
typedef _Note = ({String? holiday, List<EventRow> events});

/// A day's small line on the ruler: its holiday and event titles in one
/// line (condensed, the whole on hover / long press). A tap edits the
/// first event; a holiday alone only shows its name.
class _RulerNote extends StatelessWidget {
  const _RulerNote({
    super.key,
    required this.note,
    required this.color,
    this.onEvent,
  });

  final _Note note;
  final Color color;
  final ValueChanged<EventRow>? onEvent;

  static _Note? of(ChartDays days, DateTime day) {
    final holiday = days.holidayName(day);
    final events = days.eventsOn(day);
    if (holiday == null && events.isEmpty) return null;
    return (holiday: holiday, events: events);
  }

  @override
  Widget build(BuildContext context) {
    final words = [
      ?note.holiday,
      for (final e in note.events) e.title,
    ].join(' · ');
    final text = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: FitText(
        words,
        style: TextStyle(
          fontSize: 10,
          height: 1.4,
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    final first = note.events.firstOrNull;
    if (first == null || onEvent == null) {
      return Tooltip(message: words, child: text);
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onEvent!(first),
      child: text,
    );
  }
}

/// The ruler's day numbers and weekdays on one [DayLabels] rung: every
/// day's while the wider of the two fits its cell squeezed; else on the
/// days the ladder numbers, a weekday under each number.
class _HeaderPainter extends CustomPainter {
  _HeaderPainter({
    required this.window,
    required this.today,
    required this.days,
    required this.marks,
    required this.muted,
    required this.red,
    required this.style,
    required this.lang,
    required this.labelWidth,
    required this.dateTop,
    required this.noteTop,
    required this.grid,
    this.weekdayTop,
  });

  /// The faint lines of a sheet's grid: one at each day's edge through
  /// the date, weekday and event rows, one between rows.
  final Color grid;
  final double noteTop;

  final double labelWidth;
  final ChartWindow window;
  final int today;
  final ChartDays days;

  /// The numbers' colours for marked days.
  final Map<DayKind, Color> marks;
  final Color muted;
  final Color red;
  final TextStyle style;
  final Lang lang;
  final double dateTop;

  /// Null hides the weekdays.
  final double? weekdayTop;

  TextPainter _text(
    String s,
    Color color, {
    double size = 11,
    bool bold = false,
    double spacing = 0,
  }) => TextPainter(
    text: TextSpan(
      text: s,
      style: style.copyWith(
        fontSize: size,
        color: color,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        letterSpacing: spacing == 0 ? null : spacing,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();

  /// One row of day labels at [top]: [text] of each day [labels] numbers.
  void _row(
    Canvas canvas,
    DayLabels labels,
    double top,
    double size,
    String Function(DateTime d) text,
  ) {
    final dw = labels.dayWidth;
    final every = labels.step == 1;
    for (var i = 0; i < window.days; i++) {
      final d = window.dayAt(i);
      // Every day's when it fits its cell (squeezed if need be); else
      // one where its stretch starts (and today's, always), none so near
      // today that the two would touch.
      final near = !every && i != today && (i - today).abs() * dw < labels.need;
      if (i != today && (!labels.labelled(i) || near)) continue;
      final s = text(d);
      final color = dayLabelInk(
        d,
        today: i == today,
        kind: days.kindOf(d),
        marks: marks,
        muted: muted,
        red: red,
      );
      var t = _text(s, color, size: size, bold: i == today);
      if (!every) {
        t.paint(canvas, Offset(i * dw + 2, top));
        continue;
      }
      // In its cell: letter gaps, then narrower, as FitText does.
      final fit = fitWord(width: t.width, gaps: s.length - 1, room: dw);
      if (fit.spacing != 0) {
        t = _text(s, color, size: size, bold: i == today, spacing: fit.spacing);
      }
      final w = t.width * fit.scaleX;
      canvas
        ..save()
        ..translate(i * dw + (dw - w) / 2, top)
        ..scale(fit.scaleX, 1);
      t.paint(canvas, Offset.zero);
      canvas.restore();
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    ChartPaints.background++;
    final dw = size.width / window.days;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    _grid(canvas, size, dw);
    // One rung for both rows: a weekday under every number.
    final labels = DayLabels(window, dw, labelWidth);
    _row(canvas, labels, dateTop, 11, (d) => '${d.day}');
    if (weekdayTop case final y?) {
      final names = weekdayNames(lang);
      _row(canvas, labels, y, 10, (d) => names[d.weekday - 1]);
    }
    canvas.restore();
  }

  /// Under the labels: a line at every day's edge from the date row down,
  /// and one over every row and under the last.
  void _grid(Canvas canvas, Size size, double dw) {
    paintDayLines(canvas, window, dw, dateTop, size.height, grid);
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final y in [dateTop, ?weekdayTop, noteTop, size.height - 1]) {
      final at = y.roundToDouble() + 0.5;
      canvas.drawLine(Offset(0, at), Offset(size.width, at), line);
    }
  }

  @override
  bool shouldRepaint(_HeaderPainter old) =>
      old.grid != grid ||
      old.noteTop != noteTop ||
      old.window != window ||
      old.today != today ||
      old.muted != muted ||
      old.lang != lang ||
      old.labelWidth != labelWidth ||
      old.dateTop != dateTop ||
      old.weekdayTop != weekdayTop ||
      !mapEquals(old.marks, marks) ||
      old.days != days;
}
