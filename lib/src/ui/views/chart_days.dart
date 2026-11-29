// What the days look like: numbered stretches, days off and holidays, the
// background, today and the date ruler.
part of 'chart.dart';

/// The one rule of the grey bands: the [index]th stretch (of days, a
/// month, a year) is banded when odd — the days' columns, the ruler's
/// month and year cells alike.
bool chartBand(int index) => index.isOdd;

/// Which day columns carry a number and how the stripes run: every
/// [step] days, the step the smallest that leaves a number its real width.
/// Anchored to the calendar, not the window, so scrolling never moves which
/// days are numbered. Steps under a week count days; a week or more starts
/// on Mondays.
@immutable
class DayLabels {
  DayLabels(this.window, this.dayWidth, double numberWidth)
    : need = numberWidth,
      step = _steps.firstWhere(
        (k) => numberFits(numberWidth, dayWidth * k),
        orElse: () => _steps.last,
      );

  static const _steps = [1, 2, 3, 7, 14, 28];

  final ChartWindow window;
  final double dayWidth;

  /// Pixels the widest number takes unsqueezed.
  final double need;
  final int step;

  static int _epochDay(DateTime d) =>
      DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;

  /// Weeks counted from a Monday (1970-01-01 was a Thursday).
  static int _week(int epochDay) => (epochDay + 3) ~/ 7;

  int _block(DateTime d) {
    final e = _epochDay(d);
    return step < 7 ? e ~/ step : _week(e) ~/ (step ~/ 7);
  }

  /// The first day of its stripe carries the number.
  bool labelled(int i) =>
      _block(window.dayAt(i - 1)) != _block(window.dayAt(i));

  /// Alternate stripes, Excel-like: one per numbered stretch.
  bool shaded(int i) => chartBand(_block(window.dayAt(i)));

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

/// How wide a day number is drawn: the widest two digits at the header's
/// size.
double chartNumberWidth(BuildContext context) {
  final style = DefaultTextStyle.of(context).style.copyWith(fontSize: 11);
  return (TextPainter(
    text: TextSpan(text: '30', style: style),
    textDirection: TextDirection.ltr,
  )..layout()).width;
}

/// What a day is to the chart's background and header.
enum DayKind { plain, rest, off, holiday }

/// The days a chart marks: the usual rest weekdays, the user's own days
/// off and public holidays (by UTC midnight, with their names). One rule
/// for every chart's background and header: a day off wins over a
/// holiday, a holiday over a rest weekday.
@immutable
class ChartDays {
  const ChartDays({
    this.restWeekdays = const {DateTime.saturday, DateTime.sunday},
    this.daysOff = const [],
    this.holidays = const {},
    this.events = const [],
  });

  final Set<int> restWeekdays;
  final List<DaysOff> daysOff;
  final Map<DateTime, String> holidays;

  /// Events on no episode (the date ruler's): days off and the user's
  /// own dated notes, titled on the ruler.
  final List<EventRow> events;

  /// The ruler's events on [day].
  List<EventRow> eventsOn(DateTime day) => [
    for (final e in events)
      if (e.date.year == day.year &&
          e.date.month == day.month &&
          e.date.day == day.day)
        e,
  ];

  static DateTime _key(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  DayKind kindOf(DateTime day) {
    if (daysOff.any((o) => o.contains(day))) return DayKind.off;
    if (holidays.containsKey(_key(day))) return DayKind.holiday;
    if (restWeekdays.contains(day.weekday)) return DayKind.rest;
    return DayKind.plain;
  }

  /// The holiday's name on [day], if it is one.
  String? holidayName(DateTime day) => holidays[_key(day)];

  @override
  bool operator ==(Object other) =>
      other is ChartDays &&
      setEquals(other.restWeekdays, restWeekdays) &&
      listEquals(
        [for (final o in other.daysOff) (o.start, o.end)],
        [for (final o in daysOff) (o.start, o.end)],
      ) &&
      mapEquals(other.holidays, holidays) &&
      listEquals(other.events, events);

  @override
  int get hashCode =>
      Object.hash(restWeekdays.length, daysOff.length, holidays.length);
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

/// The ruler's grid lines (a sheet's default grid): the panel's line,
/// lighter.
Color chartGrid(BuildContext context) {
  final c = AppColors.of(context);
  return Color.lerp(c.panel, c.line, 0.7)!;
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

/// How strongly a marked day's colour washes its column.
double chartMarkAlpha(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? 0.13 : 0.075;

/// The colour today's column is washed with, light or dark.
Color chartTodayWash(BuildContext context) {
  final red = Theme.of(context).colorScheme.error;
  final dark = Theme.of(context).brightness == Brightness.dark;
  return red.withValues(alpha: dark ? 0.16 : 0.09);
}

/// The background layer: rest-day shading and, when days are wide enough,
/// faint day lines. Changes only with the window, rest days or theme.
class _BackgroundPainter extends CustomPainter {
  _BackgroundPainter({
    required this.window,
    required this.days,
    required this.stripe,
    required this.wash,
    required this.numberWidth,
    this.grid,
  });

  final ChartWindow window;
  final ChartDays days;

  /// A line at each day's edge in this colour ([BodyGrid]); null: none.
  final Color? grid;

  /// Every other numbered stretch (Excel-like bands).
  final Color stripe;

  /// Marked days' fills (opaque: in place of the band, not over it).
  final Map<DayKind, Color> wash;
  final double numberWidth;

  @override
  void paint(Canvas canvas, Size size) {
    ChartPaints.background++;
    final dw = size.width / window.days;
    final labels = DayLabels(window, dw, numberWidth);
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
    if (grid case final g? when dw >= ChartHeader.minGridDay) {
      final line = Paint()
        ..color = g
        ..strokeWidth = 1;
      for (var i = 1; i < window.days; i++) {
        final x = (i * dw).roundToDouble() - 0.5;
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
      }
    }
  }

  @override
  bool shouldRepaint(_BackgroundPainter old) =>
      old.grid != grid ||
      old.window != window ||
      old.stripe != stripe ||
      !mapEquals(old.wash, wash) ||
      old.numberWidth != numberWidth ||
      old.days != days;
}

/// The today layer: today's whole column, washed, on the same day grid
/// as the bars.
class _TodayPainter extends CustomPainter {
  _TodayPainter({
    required this.window,
    required this.today,
    required this.wash,
  });

  final ChartWindow window;
  final int today;
  final Color wash;

  @override
  void paint(Canvas canvas, Size size) {
    ChartPaints.today++;
    if (today < 0 || today >= window.days) return;
    final dw = size.width / window.days;
    canvas.drawRect(
      Rect.fromLTWH(today * dw, 0, dw, size.height),
      Paint()..color = wash,
    );
  }

  @override
  bool shouldRepaint(_TodayPainter old) =>
      old.window != window || old.today != today || old.wash != wash;
}

/// Background and today layers for one strip of days (header or body),
/// each behind its own repaint boundary.
class _DayLayers extends StatelessWidget {
  const _DayLayers({
    required this.window,
    required this.today,
    required this.days,
    this.columns = false,
  });

  /// A grid line at each day's edge (the board's body, by [chartBodyGrid]).
  final bool columns;

  final ChartWindow window;
  final DateTime today;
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
              numberWidth: chartNumberWidth(context),
              grid: columns ? chartGrid(context) : null,
            ),
          ),
        ),
        RepaintBoundary(
          child: CustomPaint(
            painter: _TodayPainter(
              window: window,
              today: window.indexOf(today),
              wash: chartTodayWash(context),
            ),
          ),
        ),
      ],
    );
  }
}

/// The chart body's grid, a proposal for the user to pick (2026-11-29):
/// [none] is today's look, a line under each row only; [columns] a line
/// at each day's edge and none under rows; [sheet] both, in the ruler's
/// faint grid colour. Not a setting yet: [none] until one is chosen.
enum BodyGrid { none, columns, sheet }

final chartBodyGrid = ValueNotifier<BodyGrid>(BodyGrid.none);

/// Which ruler rows each chart tab shows (this device's; the main file
/// keeps them in DeviceSettings). The day numbers and the events' line
/// always show.
final rulerRows = {
  for (final tab in RulerTab.values)
    tab: ValueNotifier<RulerRows>(defaultRulerRows),
};

/// The ruler rows before a tab is tuned: all of them (유저 2026-11-28).
const RulerRows defaultRulerRows = (year: true, month: true, weekday: true);

/// The ruler's row names, for the corner over the row names: year,
/// month, date, weekday, events — the rows [rows] shows, each at its
/// ruler row's height, small and right-aligned, like a sheet's row heads.
class RulerHeads extends StatelessWidget {
  const RulerHeads({super.key, required this.rows});

  final RulerRows rows;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final at = ChartHeader.layout(rows);
    Widget head(String key, String text, double top, double height) =>
        Positioned(
          key: Key('ruler-head-$key'),
          top: top,
          height: height,
          left: 0,
          right: 8,
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.fade,
              softWrap: false,
              style: TextStyle(fontSize: 10, color: c.muted),
            ),
          ),
        );
    return SizedBox(
      height: at.height,
      child: Stack(
        children: [
          if (rows.year)
            head('year', S.rulerYear.t, at.year, ChartHeader.spanRow),
          if (rows.month)
            head('month', S.rulerMonth.t, at.month, ChartHeader.spanRow),
          head('date', S.rulerDate.t, at.date, ChartHeader.dateRow),
          if (rows.weekday)
            head(
              'weekday',
              S.rulerWeekday.t,
              at.weekday,
              ChartHeader.weekdayRow,
            ),
          head('events', S.rulerEvents.t, at.note, ChartHeader.noteRow),
        ],
      ),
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
    this.onDayLongPress,
    this.onEvent,
  });

  final ChartWindow window;
  final DateTime today;
  final ChartDays days;
  final RulerRows rows;

  /// A long press on a day of the ruler: a new event of no episode there
  /// (a day off, a note); null leaves the ruler read-only.
  final ValueChanged<DateTime>? onDayLongPress;

  /// A ruler event tapped: edit or remove it.
  final ValueChanged<EventRow>? onEvent;

  static const spanRow = 15.0;
  static const dateRow = 17.0;
  static const weekdayRow = 14.0;
  static const noteRow = 16.0;

  /// The ruler's first row starts this far down.
  static const top = 2.0;

  /// Narrower days than this get no lines of their own (a grey wash).
  static const minGridDay = 6.0;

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

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final style = DefaultTextStyle.of(context).style;
    final at = layout(rows);
    final slide = context.getInheritedWidgetOfExactType<_SlideScope>()?.slide;
    return SizedBox(
      height: at.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _DayLayers(window: window, today: today, days: days),
          RepaintBoundary(
            child: CustomPaint(
              painter: _HeaderPainter(
                window: window,
                today: window.indexOf(today),
                days: days,
                marks: dayMarkColors(context),
                muted: c.muted,
                red: Theme.of(context).colorScheme.error,
                style: style,
                lang: appLang.value,
                numberWidth: chartNumberWidth(context),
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
          // The ruler's long press, and its names: a holiday's, the
          // events' titles — small, on the last line.
          LayoutBuilder(
            builder: (context, box) {
              final dw = box.maxWidth / window.days;
              return Stack(
                children: [
                  if (onDayLongPress case final press?)
                    Positioned.fill(
                      child: GestureDetector(
                        key: const Key('ruler-press'),
                        behavior: HitTestBehavior.translucent,
                        onLongPressStart: (d) {
                          final i = (d.localPosition.dx / dw).floor();
                          press(window.dayAt(i.clamp(0, window.days - 1)));
                        },
                      ),
                    ),
                  for (var i = 0; i < window.days; i++)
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
                ],
              );
            },
          ),
        ],
      ),
    );
  }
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
    final hi = lo + window.shown * dw;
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
      String Function(DateTime d) name,
    ) {
      const h = ChartHeader.spanRow;
      for (final cell in spanCells(window, first, next)) {
        final x0 = cell.from * dw;
        final x1 = cell.to * dw;
        if (chartBand(index(cell.day))) {
          canvas.drawRect(Rect.fromLTRB(x0, top, x1, top + h), banded);
        }
        // Only a merged cell's edges, not its days'.
        final edge = x0.roundToDouble() - 0.5;
        if (edge > 0) {
          canvas.drawLine(Offset(edge, top), Offset(edge, top + h), line);
        }
        final t = TextPainter(
          text: TextSpan(
            text: name(cell.day),
            style: style.copyWith(
              fontSize: 11,
              color: ink,
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        // Never drawn past its own cell.
        canvas.save();
        canvas.clipRect(Rect.fromLTRB(x0, top, x1, top + h));
        t.paint(canvas, Offset(spanLabelX(x0, x1, t.width, lo, hi), top));
        canvas.restore();
        t.dispose();
      }
      final under = (top + h).roundToDouble() - 0.5;
      canvas.drawLine(Offset(0, under), Offset(size.width, under), line);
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

/// The ruler's day numbers and weekdays, each by [numberFits]: every
/// day's while it fits its cell squeezed; else one per stretch.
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
    required this.numberWidth,
    required this.dateTop,
    required this.noteTop,
    required this.grid,
    this.weekdayTop,
  });

  /// The faint lines of a sheet's grid: one at each day's edge through
  /// the date, weekday and event rows, one between rows.
  final Color grid;
  final double noteTop;

  final double numberWidth;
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

  /// One row of day labels at [top]: [text] of each day, [width] the
  /// widest one's.
  void _row(
    Canvas canvas,
    double dw,
    double top,
    double width,
    double size,
    String Function(DateTime d) text,
  ) {
    final labels = DayLabels(window, dw, width);
    final every = labels.step == 1;
    for (var i = 0; i < window.days; i++) {
      final d = window.dayAt(i);
      // Every day's when it fits its cell (squeezed if need be); else
      // one where its stretch starts (and today's, always), none so near
      // today that the two would touch.
      final near = !every && i != today && (i - today).abs() * dw < labels.need;
      if (i != today && (!labels.labelled(i) || near)) continue;
      final s = text(d);
      final color = i == today ? red : (marks[days.kindOf(d)] ?? muted);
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
    _row(canvas, dw, dateTop, numberWidth, 11, (d) => '${d.day}');
    if (weekdayTop case final y?) {
      final names = weekdayNames(lang);
      final widest = [for (final n in names) _text(n, muted, size: 10).width]
          .reduce((a, b) => a > b ? a : b);
      _row(canvas, dw, y, widest, 10, (d) => names[d.weekday - 1]);
    }
    canvas.restore();
  }

  /// Under the labels: a line at every day's edge from the date row down
  /// (none when days are too narrow to tell apart), one over each row.
  void _grid(Canvas canvas, Size size, double dw) {
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;
    if (dw >= ChartHeader.minGridDay) {
      for (var i = 1; i < window.days; i++) {
        final x = (i * dw).roundToDouble() - 0.5;
        canvas.drawLine(Offset(x, dateTop), Offset(x, size.height), line);
      }
    }
    for (final y in [dateTop, ?weekdayTop, noteTop]) {
      if (y <= ChartHeader.top) continue;
      final at = y.roundToDouble() - 0.5;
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
      old.numberWidth != numberWidth ||
      old.dateTop != dateTop ||
      old.weekdayTop != weekdayTop ||
      !mapEquals(old.marks, marks) ||
      old.days != days;
}
