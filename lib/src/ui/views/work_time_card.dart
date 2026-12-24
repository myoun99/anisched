// Time drawn a day (유저 2026-11-30): the statistics tab's work-time card —
// bars or a calendar over a week, a month or a year, split by stage,
// client or work; a day picked in either opens that day below.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../controllers/unit_actions.dart' show startOfDay;
import '../../models/work_time.dart';
import '../../models/work_day.dart';
import '../../services/catalogue_reader.dart';

import '../format.dart';
import '../palette.dart';
import '../text/strings.dart';
import '../theme.dart';
import '../widgets.dart';
import 'chart.dart';

/// A part of a day's time, coloured and named for the screen: a stage's,
/// a work's or a client's ([WorkTimeKey]).
typedef WorkShare = ({String key, String name, Color color, Duration time});

Duration _sum(Iterable<WorkShare> shares) =>
    shares.fold(Duration.zero, (a, s) => a + s.time);

/// [k]'s name on screen: a stage's in the screen's language, time with
/// no card by its own word, the rest as the document names them.
String workKeyName(WorkTimeKey k, WorkTimeBy by) => k.id == WorkTimeKey.none
    ? S.wtNone.t
    : (by == WorkTimeBy.stage ? stageText(k.label) : k.label);

/// [k]'s colour: its own (a client's), a stage's, else one of the
/// swatches, the same one for the same key every time.
Color workKeyColor(WorkTimeKey k, WorkTimeBy by) {
  if (ownColor(k.color) case final own?) return own;
  if (k.id == WorkTimeKey.none) return const Color(0xFFB8BCC6);
  if (by == WorkTimeBy.stage) return stageColor(k.label);
  final id = int.tryParse(k.id.substring(k.id.indexOf(':') + 1)) ?? 0;
  return by == WorkTimeBy.work ? workColorOf(id) : clientColorOf(id);
}

/// The key a stretch falls under when the time is split [by].
String workStretchKey(WorkStretch s, WorkTimeBy by) =>
    switch (by) {
      WorkTimeBy.stage => s.stageName == null ? null : 'stage:${s.stageName}',
      WorkTimeBy.work => s.workId == null ? null : 'work:${s.workId}',
      WorkTimeBy.client => s.clientId == null ? null : 'client:${s.clientId}',
    } ??
    WorkTimeKey.none;

/// How the card draws the days.
enum WorkTimeLook {
  bars(Icons.bar_chart, S.wtBars),
  calendar(Icons.calendar_view_month, S.wtCalendar);

  const WorkTimeLook(this.icon, this.word);

  final IconData icon;
  final S word;
}

/// What a day's time is split by ([WorkTimeBy]), as a choice on screen:
/// the bars' colours and the opened day's rows follow.
extension WorkTimeByLook on WorkTimeBy {
  IconData get icon => switch (this) {
    WorkTimeBy.stage => Icons.layers_outlined,
    WorkTimeBy.client => Icons.business_outlined,
    WorkTimeBy.work => Icons.movie_outlined,
  };

  S get word => switch (this) {
    WorkTimeBy.stage => S.stage,
    WorkTimeBy.client => S.client,
    WorkTimeBy.work => S.title,
  };
}

/// The stretch of days the card shows, turned a page at a time.
enum WorkSpan {
  week(S.bWeek),
  month(S.bMonth),
  year(S.bYear);

  const WorkSpan(this.word);

  final S word;

  /// The span holding [d]: its first day and the day after its last.
  /// Weeks start on Monday, as the app's weekdays do.
  (DateTime, DateTime) around(DateTime d) => switch (this) {
    week => (
      DateTime(d.year, d.month, d.day - (d.weekday - 1)),
      DateTime(d.year, d.month, d.day - (d.weekday - 1) + 7),
    ),
    month => (DateTime(d.year, d.month), DateTime(d.year, d.month + 1)),
    year => (DateTime(d.year), DateTime(d.year + 1)),
  };

  /// [from] a page on (or back).
  DateTime turned(DateTime from, int pages) => switch (this) {
    week => DateTime(from.year, from.month, from.day + 7 * pages),
    month => DateTime(from.year, from.month + pages),
    year => DateTime(from.year + pages),
  };

  /// The span's own words: 「11/23 – 11/29」 · 「2026/11」 · 「2026」.
  String words(DateTime from, DateTime to) => switch (this) {
    week =>
      '${from.month}/${from.day} – '
          '${to.subtract(const Duration(days: 1)).month}/'
          '${to.subtract(const Duration(days: 1)).day}',
    month => '${from.year}/${from.month}',
    year => '${from.year}',
  };
}

/// A day to open in the work-time card (the dashboard's 「오늘 작업」): the
/// card takes it — its week, that day opened, itself brought into sight
/// — and clears it.
final workTimeDay = ValueNotifier<DateTime?>(null);

/// The work-time card.
class WorkTimeCard extends StatefulWidget {
  const WorkTimeCard({
    super.key,
    required this.now,
    required this.reader,
    this.clientId,
    this.workId,
    this.refresh = 0,
  });

  final DateTime now;

  /// Where the time is read: `workTime` for the days, `workDay` for one
  /// opened.
  final CatalogueReader reader;

  /// The statistics tab's filter: only this client's, this work's time
  /// (time with no card then falls out, as in the tab's figures).
  final int? clientId;
  final int? workId;

  /// Bumped when the document changed: the card reads again.
  final int refresh;

  @override
  State<WorkTimeCard> createState() => _WorkTimeCardState();
}

class _WorkTimeCardState extends State<WorkTimeCard> {
  var _look = WorkTimeLook.bars;
  var _split = WorkTimeBy.stage;
  var _span = WorkSpan.week;
  late DateTime _at = widget.now;
  DateTime? _picked;
  WorkTime? _time;
  WorkDayDetail? _detail;
  int _asked = 0;

  (DateTime, DateTime) get _range => _span.around(_at);

  @override
  void initState() {
    super.initState();
    workTimeDay.addListener(_openDay);
    if (workTimeDay.value == null) {
      unawaited(_load());
    } else {
      _openDay();
    }
  }

  @override
  void dispose() {
    workTimeDay.removeListener(_openDay);
    super.dispose();
  }

  /// [workTimeDay] named a day: its week, that day opened, the card in
  /// sight.
  void _openDay() {
    final asked = workTimeDay.value;
    if (asked == null) return;
    workTimeDay.value = null;
    _set(() {
      _span = WorkSpan.week;
      _at = asked;
      _picked = chartDay(asked);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(Scrollable.ensureVisible(context, alignment: 0.1));
    });
  }

  @override
  void didUpdateWidget(WorkTimeCard old) {
    super.didUpdateWidget(old);
    if (old.refresh != widget.refresh ||
        old.reader != widget.reader ||
        old.clientId != widget.clientId ||
        old.workId != widget.workId) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final ask = ++_asked;
    final (from, to) = _range;
    final time = await widget.reader.workTime(
      from: from,
      to: to,
      clientId: widget.clientId,
      workId: widget.workId,
    );
    final picked = _picked;
    // Noon: inside the work day whatever hour it starts at.
    final detail = picked == null
        ? null
        : await widget.reader.workDay(
            day: DateTime(picked.year, picked.month, picked.day, 12),
            clientId: widget.clientId,
            workId: widget.workId,
          );
    if (!mounted || ask != _asked) return;
    setState(() {
      _time = time;
      _detail = detail;
    });
  }

  /// The days as the bars and the calendar take them: each day's parts
  /// in the legend's order, named and coloured for the split.
  List<_Day> get _days {
    final time = _time;
    if (time == null) return const [];
    return [
      for (final d in time.days)
        _Day(dateOf(d.day), DayKind.values.byName(d.kind.name), [
          for (final p in time.parts(d, _split))
            (
              key: p.key.id,
              name: workKeyName(p.key, _split),
              color: workKeyColor(p.key, _split),
              time: p.worked,
            ),
        ]),
    ];
  }

  void _set(VoidCallback change) {
    setState(change);
    unawaited(_load());
  }

  /// The day a mouse rests on: said whole under the chart (a calendar's
  /// cell has room for digits at most).
  DateTime? _hovered;

  void _hover(DateTime? day) {
    if (day != _hovered) setState(() => _hovered = day);
  }

  /// The colours' names, shut until asked for.
  bool _legend = false;

  /// A day picked in the bars or the calendar; the same day again shuts
  /// it.
  void _pick(DateTime day) => _set(() {
    _picked = _picked == day ? null : day;
    if (_picked == null) _detail = null;
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final (from, to) = _range;
    final days = _days;
    final goal = _time?.goal;
    final total = _time?.total ?? Duration.zero;
    final worked = days.where((d) => d.shares.isNotEmpty).length;
    final average = worked == 0
        ? null
        : Duration(seconds: total.inSeconds ~/ worked);
    final picked = _picked;
    return Panel(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
      child: Column(
        key: const Key('work-time'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          // The name, then the two choices as icons (their words on
          // hover): how it is drawn, what it is split by.
          Row(
            children: [
              Expanded(
                child: Text(
                  S.kWorked.t,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              for (final s in WorkTimeBy.values)
                ToolbarButton(
                  key: Key('wt-split-${s.name}'),
                  label: s.word.t,
                  icon: s.icon,
                  selected: s == _split,
                  // Every split came with the read: no reading again.
                  onTap: () => setState(() => _split = s),
                ),
              ToolbarButton(
                key: const Key('wt-legend'),
                label: S.wtLegend.t,
                icon: Icons.legend_toggle,
                selected: _legend,
                onTap: () => setState(() => _legend = !_legend),
              ),
              const SizedBox(width: 8),
              for (final l in WorkTimeLook.values)
                ToolbarButton(
                  key: Key('wt-look-${l.name}'),
                  label: l.word.t,
                  icon: l.icon,
                  selected: l == _look,
                  onTap: () => setState(() => _look = l),
                ),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              // Narrower than its words (a long language on a small
              // phone), the group shrinks rather than spill.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 2,
                  children: [
                    for (final s in WorkSpan.values)
                      ToolbarButton(
                        key: Key('wt-span-${s.name}'),
                        label: s.word.t,
                        showLabel: true,
                        selected: s == _span,
                        onTap: () => _set(() {
                          _span = s;
                          _picked = null;
                          _detail = null;
                        }),
                      ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: const Key('wt-back'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.chevron_left, size: 20),
                    onPressed: () => _set(() => _at = _span.turned(from, -1)),
                  ),
                  Text(
                    _span.words(from, to),
                    key: const Key('wt-range'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  IconButton(
                    key: const Key('wt-on'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.chevron_right, size: 20),
                    onPressed: () => _set(() => _at = _span.turned(from, 1)),
                  ),
                ],
              ),
            ],
          ),
          Wrap(
            spacing: 22,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              _Figure(S.wtTotal.t, formatWorked(total), big: true),
              if (average != null)
                _Figure(
                  S.wtAvg.t,
                  formatWorked(average),
                  mark: _LineMark(c.muted, dashed: true),
                ),
              if (goal case final g?)
                _Figure(
                  S.wtGoal.t,
                  formatWorked(g),
                  mark: _LineMark(Theme.of(context).colorScheme.primary),
                ),
            ],
          ),
          SizedBox(
            height: _look == WorkTimeLook.bars ? 170 : null,
            child: _look == WorkTimeLook.bars
                ? _Bars(
                    span: _span,
                    from: from,
                    to: to,
                    days: days,
                    today: chartDay(widget.now),
                    picked: picked,
                    average: _span == WorkSpan.year ? null : average,
                    goal: _span == WorkSpan.year ? null : goal,
                    onPick: _span == WorkSpan.year ? null : _pick,
                    onHover: _hover,
                  )
                : _Calendar(
                    from: from,
                    to: to,
                    days: days,
                    today: chartDay(widget.now),
                    picked: picked,
                    goal: goal,
                    onPick: _pick,
                    onHover: _hover,
                  ),
          ),
          // The day under the mouse, said whole; the line keeps its
          // height so nothing below moves.
          SizedBox(
            height: 16,
            child: switch (days.where((d) => d.day == _hovered).firstOrNull) {
              final d? => Text(
                '${formatDate(startOfDay(d.day))}  ${formatWorked(_sum(d.shares))}',
                key: const Key('wt-hover'),
                style: TextStyle(fontSize: 11, color: c.muted),
              ),
              null => null,
            },
          ),
          if (_legend)
            Wrap(
              key: const Key('wt-legend-rows'),
              spacing: 14,
              runSpacing: 4,
              children: [
                for (final k in _time?.keys(_split) ?? const <WorkTimeKey>[])
                  if (k.total > Duration.zero)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 5,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: workKeyColor(k, _split),
                            border: Border.all(
                              color: barInk.withValues(alpha: 0.3),
                            ),
                            borderRadius: BorderRadius.circular(2),
                          ),
                          child: const SizedBox.square(dimension: 10),
                        ),
                        Text(
                          '${workKeyName(k, _split)}  '
                          '${formatWorked(k.total)}',
                          style: TextStyle(fontSize: 11, color: c.muted),
                        ),
                      ],
                    ),
              ],
            ),
          if (picked != null)
            if (_detail case final d?) WorkDayOpened(detail: d, by: _split),
        ],
      ),
    );
  }
}

/// A named figure of the card: 「합계 31시간 40분」.
class _Figure extends StatelessWidget {
  const _Figure(this.name, this.value, {this.big = false, this.mark});

  final String name;
  final String value;
  final bool big;

  /// The line this figure is drawn as on the bars.
  final Widget? mark;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(name, style: TextStyle(fontSize: 11, color: c.muted)),
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            ?mark,
            Text(
              value,
              style: TextStyle(
                fontSize: big ? 20 : 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A short line as a figure's legend: dashed for the average, solid for
/// the goal — the two never read as one.
class _LineMark extends StatelessWidget {
  const _LineMark(this.color, {this.dashed = false});

  final Color color;
  final bool dashed;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(16, 2),
    painter: _LinePainter(color, dashed: dashed),
  );
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.color, {required this.dashed});

  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) =>
      paintLevel(canvas, 0, size.width, size.height / 2, color, dashed: dashed);

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.color != color || old.dashed != dashed;
}

/// A level line from [x0] to [x1] at [y]: dashed (the average) or solid
/// (the goal).
void paintLevel(
  Canvas canvas,
  double x0,
  double x1,
  double y,
  Color color, {
  required bool dashed,
}) {
  final p = Paint()
    ..color = color
    ..strokeWidth = 1.4;
  if (!dashed) {
    canvas.drawLine(Offset(x0, y), Offset(x1, y), p);
    return;
  }
  for (var x = x0; x < x1; x += 7) {
    canvas.drawLine(Offset(x, y), Offset((x + 4).clamp(x0, x1), y), p);
  }
}

/// The days as stacked bars — a year as its twelve months.
class _Bars extends StatelessWidget {
  const _Bars({
    required this.span,
    required this.from,
    required this.to,
    required this.days,
    required this.today,
    required this.picked,
    required this.average,
    required this.goal,
    required this.onPick,
    required this.onHover,
  });

  /// The day a mouse rests on (null: none).
  final ValueChanged<DateTime?> onHover;

  final WorkSpan span;
  final DateTime from;
  final DateTime to;
  final List<_Day> days;
  final DateTime today;
  final DateTime? picked;
  final Duration? average;
  final Duration? goal;
  final ValueChanged<DateTime>? onPick;

  /// The columns: a day each, or a month each over a year.
  List<_Column> _columns() {
    if (span != WorkSpan.year) {
      final by = {for (final d in days) d.day: d};
      return [
        for (
          var d = dateOf(from);
          d.isBefore(dateOf(to));
          d = d.add(const Duration(days: 1))
        )
          _Column(
            day: d,
            top: span == WorkSpan.week
                ? weekdayNames()[d.weekday - 1]
                : (d.day == 1 || d.weekday == DateTime.monday
                      ? '${d.day}'
                      : null),
            bottom: span == WorkSpan.week ? '${d.day}' : null,
            shares: by[d]?.shares ?? const [],
            kind: by[d]?.kind ?? DayKind.plain,
            sunday: d.weekday == DateTime.sunday,
          ),
      ];
    }
    return [
      for (var m = 1; m <= 12; m++)
        _Column(
          day: dateOf(DateTime(from.year, m)),
          top: '$m',
          shares: [
            for (final d in days)
              if (d.day.month == m) ...d.shares,
          ],
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final columns = _columns();
    return LayoutBuilder(
      builder: (context, box) {
        // The column's day under a point (null off the columns, and over
        // a year's months).
        DateTime? dayAt(Offset p) {
          if (onPick == null) return null;
          final w = (box.maxWidth - _BarsPainter.axis) / columns.length;
          final i = ((p.dx - _BarsPainter.axis) / w).floor();
          return i >= 0 && i < columns.length ? columns[i].day : null;
        }

        return MouseRegion(
          onHover: (e) => onHover(dayAt(e.localPosition)),
          onExit: (_) => onHover(null),
          child: GestureDetector(
            key: const Key('wt-bars'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              if (dayAt(d.localPosition) case final day?) onPick!(day);
            },
            child: CustomPaint(
              size: Size.infinite,
              painter: _BarsPainter(
                base: DefaultTextStyle.of(context).style,
                columns: columns,
                today: today,
                picked: picked,
                average: average,
                goal: goal,
                grid: c.line,
                ink: c.muted,
                strong: Theme.of(context).colorScheme.onSurface,
                red: Theme.of(context).colorScheme.error,
                pickedWash: c.selected,
                fills: chartDayFills(context),
                averageInk: c.muted,
                goalInk: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A day of the card: [chartDay]'s date, its kind, its parts.
@immutable
class _Day {
  const _Day(this.day, this.kind, this.shares);

  final DateTime day;
  final DayKind kind;
  final List<WorkShare> shares;
}

@immutable
class _Column {
  const _Column({
    required this.day,
    required this.shares,
    this.top,
    this.bottom,
    this.kind = DayKind.plain,
    this.sunday = false,
  });

  final DateTime day;
  final String? top;
  final String? bottom;
  final List<WorkShare> shares;
  final DayKind kind;
  final bool sunday;
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.base,
    required this.columns,
    required this.today,
    required this.picked,
    required this.average,
    required this.goal,
    required this.grid,
    required this.ink,
    required this.strong,
    required this.red,
    required this.pickedWash,
    required this.fills,
    required this.averageInk,
    required this.goalInk,
  });

  /// The surrounding text's style (its font): the painted words' too.
  final TextStyle base;

  /// The hours' axis, on the left.
  static const axis = 26.0;
  static const _foot = 30.0;
  static const _head = 8.0;

  final List<_Column> columns;
  final DateTime today;
  final DateTime? picked;
  final Duration? average;
  final Duration? goal;
  final Color grid;
  final Color ink;
  final Color strong;
  final Color red;
  final Color pickedWash;
  final Map<DayKind, Color> fills;
  final Color averageInk;
  final Color goalInk;

  void _text(
    Canvas canvas,
    String text,
    Offset at,
    Color color, {
    bool bold = false,
    bool right = false,
  }) {
    final t = TextPainter(
      text: TextSpan(
        text: text,
        style: base.copyWith(
          fontSize: 10,
          color: color,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    t.paint(
      canvas,
      Offset(right ? at.dx - t.width : at.dx - t.width / 2, at.dy),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (columns.isEmpty) return;
    final hours = [
      for (final col in columns) _sum(col.shares).inMinutes / 60,
      (goal?.inMinutes ?? 0) / 60,
      1.0,
    ].reduce((a, b) => a > b ? a : b);
    // A round top and four steps or so up to it.
    final step = hours <= 8
        ? 2
        : (hours <= 24 ? 4 : (hours / 4 / 10).ceil() * 10);
    final top = (hours / step).ceil() * step.toDouble();
    final bottom = size.height - _foot;
    double y(double h) => _head + (bottom - _head) * (1 - h / top);
    final w = (size.width - axis) / columns.length;
    for (final (i, col) in columns.indexed) {
      final x = axis + i * w;
      final cell = Rect.fromLTRB(x, _head, x + w, bottom);
      // The day's ground, as the charts': a day off, then the day picked.
      if (fills[col.kind] case final f?) {
        canvas.drawRect(cell, Paint()..color = f);
      }
      if (col.day == picked) canvas.drawRect(cell, Paint()..color = pickedWash);
    }
    for (var h = 0.0; h <= top; h += step) {
      canvas.drawLine(
        Offset(axis, y(h)),
        Offset(size.width, y(h)),
        Paint()..color = grid,
      );
      _text(
        canvas,
        '${h.round()}',
        Offset(axis - 5, y(h) - 6),
        ink,
        right: true,
      );
    }
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = barInk.withValues(alpha: 0.28);
    for (final (i, col) in columns.indexed) {
      final x = axis + i * w;
      final bw = w * (columns.length <= 12 ? 0.62 : 0.78);
      var base = 0.0;
      for (final s in col.shares) {
        final h = s.time.inMinutes / 60;
        if (h <= 0) continue;
        final r = Rect.fromLTRB(
          x + (w - bw) / 2,
          y(base + h),
          x + (w + bw) / 2,
          y(base),
        );
        canvas
          ..drawRect(r, Paint()..color = s.color)
          ..drawRect(r, edge);
        base += h;
      }
      final here = col.day == today || col.day == picked;
      final color = col.sunday ? red : (here ? strong : ink);
      if (col.top case final t?) {
        _text(canvas, t, Offset(x + w / 2, bottom + 3), color, bold: here);
      }
      if (col.bottom case final b?) {
        _text(canvas, b, Offset(x + w / 2, bottom + 15), color, bold: here);
      }
    }
    if (goal case final g?) {
      paintLevel(
        canvas,
        axis,
        size.width,
        y(g.inMinutes / 60),
        goalInk,
        dashed: false,
      );
    }
    if (average case final a?) {
      paintLevel(
        canvas,
        axis,
        size.width,
        y(a.inMinutes / 60),
        averageInk,
        dashed: true,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.columns != columns ||
      old.picked != picked ||
      old.today != today ||
      old.average != average ||
      old.goal != goal ||
      old.grid != grid ||
      old.strong != strong;
}

/// The days as a calendar, the darker the more: a week a row, Monday
/// first; a cell wide enough says its time in digits.
class _Calendar extends StatelessWidget {
  const _Calendar({
    required this.from,
    required this.to,
    required this.days,
    required this.today,
    required this.picked,
    required this.goal,
    required this.onPick,
    required this.onHover,
  });

  final ValueChanged<DateTime?> onHover;
  final DateTime from;
  final DateTime to;
  final List<_Day> days;
  final DateTime today;
  final DateTime? picked;
  final Duration? goal;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final first = dateOf(from);
    final count = dateOf(to).difference(first).inDays;
    // Weeks down for a month (and a week); across for a year.
    final across = count > 62;
    final lead = first.weekday - 1;
    final weeks = ((lead + count) / 7).ceil();
    return LayoutBuilder(
      builder: (context, box) {
        final cell = across
            ? (box.maxWidth - _CalendarPainter.axis) / weeks
            : box.maxWidth / 7;
        final height = across
            ? cell * 7 + _CalendarPainter.head
            : weeks * _CalendarPainter.row + _CalendarPainter.head;
        // The cell's day under a point (null off the days).
        DateTime? dayAt(Offset p) {
          final (week, day) = across
              ? (
                  ((p.dx - _CalendarPainter.axis) / cell).floor(),
                  ((p.dy - _CalendarPainter.head) / cell).floor(),
                )
              : (
                  ((p.dy - _CalendarPainter.head) / _CalendarPainter.row)
                      .floor(),
                  (p.dx / cell).floor(),
                );
          final i = week * 7 + day - lead;
          if (day < 0 || day > 6 || i < 0 || i >= count) return null;
          return first.add(Duration(days: i));
        }

        return MouseRegion(
          onHover: (e) => onHover(dayAt(e.localPosition)),
          onExit: (_) => onHover(null),
          child: GestureDetector(
            key: const Key('wt-calendar'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              if (dayAt(d.localPosition) case final day?) onPick(day);
            },
            child: CustomPaint(
              size: Size(box.maxWidth, height),
              painter: _CalendarPainter(
                base: DefaultTextStyle.of(context).style,
                first: first,
                count: count,
                across: across,
                times: {for (final d in days) dateOf(d.day): _sum(d.shares)},
                today: today,
                picked: picked,
                // The darkest at the goal, or at eight hours without one.
                full: goal ?? const Duration(hours: 8),
                tone: Theme.of(context).colorScheme.primary,
                // A day with nothing: a faint cell, still a day to press.
                empty: Color.alphaBlend(
                  c.muted.withValues(alpha: 0.09),
                  c.panel,
                ),
                ink: c.muted,
                strong: Theme.of(context).colorScheme.onSurface,
                red: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CalendarPainter extends CustomPainter {
  _CalendarPainter({
    required this.base,
    required this.first,
    required this.count,
    required this.across,
    required this.times,
    required this.today,
    required this.picked,
    required this.full,
    required this.tone,
    required this.empty,
    required this.ink,
    required this.strong,
    required this.red,
  });

  final TextStyle base;

  static const head = 16.0;
  static const row = 40.0;

  /// The weekdays' names, left of a year's weeks.
  static const axis = 18.0;

  final DateTime first;
  final int count;
  final bool across;
  final Map<DateTime, Duration> times;
  final DateTime today;
  final DateTime? picked;
  final Duration full;
  final Color tone;
  final Color empty;
  final Color ink;
  final Color strong;
  final Color red;

  TextPainter _words(
    String text,
    Color color, {
    bool bold = false,
    double size = 10,
  }) => TextPainter(
    text: TextSpan(
      text: text,
      style: base.copyWith(
        fontSize: size,
        color: color,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final lead = first.weekday - 1;
    final names = weekdayNames();
    final weeks = ((lead + count) / 7).ceil();
    final cell = across ? (size.width - axis) / weeks : size.width / 7;
    if (across) {
      for (final d in [0, 2, 4, 6]) {
        _words(
          names[d],
          d == 6 ? red : ink,
        ).paint(canvas, Offset(0, head + d * cell + (cell - 12) / 2));
      }
    } else {
      for (var d = 0; d < 7; d++) {
        final t = _words(names[d], d == 6 ? red : ink);
        t.paint(canvas, Offset(d * cell + (cell - t.width) / 2, 0));
      }
    }
    for (var i = 0; i < count; i++) {
      final day = first.add(Duration(days: i));
      final week = (lead + i) ~/ 7;
      final wd = (lead + i) % 7;
      final r = across
          ? Rect.fromLTWH(axis + week * cell, head + wd * cell, cell, cell)
          : Rect.fromLTWH(wd * cell, head + week * row, cell, row);
      final time = times[day] ?? Duration.zero;
      final share = (time.inMinutes / full.inMinutes).clamp(0.0, 1.0);
      final fill = time == Duration.zero
          ? empty
          : Color.alphaBlend(
              tone.withValues(alpha: 0.14 + 0.72 * share),
              empty,
            );
      final box = RRect.fromRectAndRadius(
        r.deflate(across ? 0.8 : 2),
        Radius.circular(across ? 2 : 5),
      );
      canvas.drawRRect(box, Paint()..color = fill);
      if (day == picked || day == today) {
        canvas.drawRRect(
          box,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = day == picked ? 1.8 : 1
            ..color = day == picked ? strong : red,
        );
      }
      if (across) {
        // A month's name over its first week.
        if (day.day == 1) {
          _words('${day.month}', ink).paint(canvas, Offset(r.left, 0));
        }
        continue;
      }
      final dark = share > 0.55;
      _words(
        '${day.day}',
        dark ? Colors.white : (wd == 6 ? red : ink),
      ).paint(canvas, Offset(r.left + 6, r.top + 5));
      if (time > Duration.zero) {
        // Digits where words do not fit; the opened day says it whole.
        final t = _words(
          '${time.inHours}:${(time.inMinutes % 60).toString().padLeft(2, '0')}',
          dark ? Colors.white : strong,
          bold: true,
          size: 11,
        );
        if (t.width <= r.width - 8) {
          t.paint(
            canvas,
            Offset(r.right - 6 - t.width, r.bottom - 6 - t.height),
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_CalendarPainter old) =>
      old.first != first ||
      old.count != count ||
      old.times != times ||
      old.picked != picked ||
      old.today != today ||
      old.full != full ||
      old.tone != tone ||
      old.empty != empty;
}

/// A day opened under the bars or the calendar (the one widget both
/// use): its date and time, when the timer ran through the day, then
/// each card's time — coloured and named by what the time is split [by].
class WorkDayOpened extends StatelessWidget {
  const WorkDayOpened({super.key, required this.detail, required this.by});

  final WorkDayDetail detail;
  final WorkTimeBy by;

  static String _clock(DateTime t) {
    final l = t.toLocal();
    return '${l.hour.toString().padLeft(2, '0')}:'
        '${l.minute.toString().padLeft(2, '0')}';
  }

  /// A stretch as its split's key: the name and colour its card goes by.
  WorkTimeKey _keyOf(WorkStretch s) => WorkTimeKey(
    workStretchKey(s, by),
    switch (by) {
          WorkTimeBy.stage => s.stageName,
          WorkTimeBy.work => s.workTitle,
          WorkTimeBy.client => s.clientName,
        } ??
        '',
    color: switch (by) {
      WorkTimeBy.stage => null,
      WorkTimeBy.work => s.workColor ?? s.clientColor,
      WorkTimeBy.client => s.clientColor,
    },
  );

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return DecoratedBox(
      key: const Key('wt-day'),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    formatDate(startOfDay(detail.day)),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  formatWorked(detail.total),
                  key: const Key('wt-day-total'),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            SizedBox(
              height: 34,
              child: CustomPaint(
                painter: _FlowPainter(
                  base: DefaultTextStyle.of(context).style,
                  start: detail.start,
                  end: detail.end,
                  blocks: [
                    for (final s in detail.stretches)
                      (s.start, s.end, workKeyColor(_keyOf(s), by)),
                  ],
                  ground: c.panelAlt,
                  ink: c.muted,
                ),
              ),
            ),
            for (final x in detail.cards)
              Row(
                spacing: 7,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: workKeyColor(_keyOf(x.first), by),
                      border: Border.all(color: barInk.withValues(alpha: 0.3)),
                      borderRadius: BorderRadius.circular(2),
                    ),
                    child: const SizedBox.square(dimension: 10),
                  ),
                  Flexible(
                    child: Text(
                      workKeyName(_keyOf(x.first), by),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      [
                        if (by != WorkTimeBy.work) ?x.first.workTitle,
                        ?x.first.episodeNumber,
                        ?x.first.unitLabel,
                        if (by != WorkTimeBy.stage)
                          if (x.first.stageName case final st?) stageText(st),
                      ].join(' '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.muted),
                    ),
                  ),
                  // When, where the row has room for it.
                  Flexible(
                    child: Text(
                      [
                        for (final s in detail.stretches)
                          if (s.card == x.card)
                            '${_clock(s.start)}–${_clock(s.end)}',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: c.muted),
                    ),
                  ),
                  Text(
                    formatWorked(x.worked),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// The day from its start, twenty-four hours across: a block where the
/// timer ran, in its share's colour.
class _FlowPainter extends CustomPainter {
  _FlowPainter({
    required this.base,
    required this.start,
    required this.end,
    required this.blocks,
    required this.ground,
    required this.ink,
  });

  final TextStyle base;

  /// The work day, start to end.
  final DateTime start;
  final DateTime end;
  final List<(DateTime, DateTime, Color)> blocks;
  final Color ground;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final whole = end.difference(start).inSeconds;
    double x(DateTime t) =>
        (t.difference(start).inSeconds / whole).clamp(0.0, 1.0) * size.width;
    const top = 4.0;
    const bottom = 18.0;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(0, top, size.width, bottom),
        const Radius.circular(3),
      ),
      Paint()..color = ground,
    );
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = barInk.withValues(alpha: 0.35);
    for (final (from, to, color) in blocks) {
      final r = Rect.fromLTRB(x(from), top, x(to), bottom);
      canvas
        ..drawRect(r, Paint()..color = color)
        ..drawRect(r, edge);
    }
    final first = start.toLocal();
    for (var h = 0; h <= 24; h += 4) {
      final at = size.width * h / 24;
      final t = TextPainter(
        text: TextSpan(
          text: '${(first.hour + h) % 24}',
          style: base.copyWith(fontSize: 10, color: ink),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      t.paint(
        canvas,
        Offset((at - t.width / 2).clamp(0, size.width - t.width), 20),
      );
    }
  }

  @override
  bool shouldRepaint(_FlowPainter old) =>
      !listEquals(old.blocks, blocks) ||
      old.start != start ||
      old.end != end ||
      old.ground != ground;
}
