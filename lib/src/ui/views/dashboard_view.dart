import 'dart:async';

import 'package:flutter/material.dart';

import '../frame.dart';
import '../../core/size_class.dart';
import '../../models/dashboard.dart';
import '../../models/progress.dart';
import '../../services/catalogue_reader.dart';
import '../catalogue_browser.dart';
import '../client_chip.dart';
import '../fit_text.dart';
import '../format.dart';
import '../palette.dart';
import '../part_line.dart';
import '../text/strings.dart';
import '../theme.dart';
import '../widgets.dart';

/// The dashboard (유저 2026-11-28): today in three numbers, cards due
/// soon, today's and tomorrow's schedule, what needs attention, and this
/// week against the last — a few cards, a group hidden when empty. Read
/// in one go ([CatalogueReader.dashboard]) whenever the tab shows or the
/// document changes.
class DashboardView extends StatefulWidget {
  const DashboardView({
    super.key,
    required this.now,
    required this.layout,
    this.reader,
    this.visible = true,
    this.refresh = 0,
    this.clientOf,
    this.onOpen,
    this.onWorked,
  });

  final DateTime now;
  final ScreenLayout layout;
  final CatalogueReader? reader;

  /// Reads only while shown (the tab keeps its state when hidden).
  final bool visible;

  /// Bumped by the shell after every write: read again.
  final int refresh;

  final ClientTag? Function(PartGroup g)? clientOf;

  /// A due card tapped: the list opens it.
  final ValueChanged<PartGroup>? onOpen;

  /// Today's work time pressed.
  final VoidCallback? onWorked;

  @override
  State<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<DashboardView> {
  Dashboard? _d;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    if (widget.visible) unawaited(_load());
  }

  @override
  void didUpdateWidget(DashboardView old) {
    super.didUpdateWidget(old);
    if (widget.visible &&
        (!old.visible ||
            old.refresh != widget.refresh ||
            old.reader != widget.reader)) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final reader = widget.reader;
    if (reader == null) return;
    final ask = ++_asked;
    final d = await reader.dashboard();
    if (mounted && ask == _asked) setState(() => _d = d);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final d = _d;
    if (d == null) {
      // Hidden, or nothing to read: nothing spins.
      if (!widget.visible || widget.reader == null) {
        return ColoredBox(color: c.panel);
      }
      return ColoredBox(
        color: c.panel,
        child: const Center(
          child: SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(
              key: Key('dash-loading'),
              strokeWidth: 2,
            ),
          ),
        ),
      );
    }
    final cards = <Widget>[
      if (d.todayPlan.isNotEmpty) _todayPlan(context, d),
      if (d.dueSoon.isNotEmpty) _dueSoon(context, d),
      if (d.events.isNotEmpty || d.holidays.isNotEmpty) _agenda(context, d),
      if (d.late > 0 || d.retakeCuts > 0 || d.waiting > 0)
        _attention(context, d),
      _week(context, d),
    ];
    return ColoredBox(
      color: c.panel,
      child: LayoutBuilder(
        builder: (context, box) {
          return ListView(
            key: const Key('dashboard'),
            padding: EdgeInsets.fromLTRB(
              12,
              12,
              12,
              12 + PillArea.room(context),
            ),
            children: [
              _tiles(context, d),
              const SizedBox(height: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: cards,
              ),
            ],
          );
        },
      ),
    );
  }

  /// Today's three numbers: cuts today asks (and, small after it, what
  /// the user's own estimate plans), cuts done, timer time.
  Widget _tiles(BuildContext context, Dashboard d) {
    final ask = _cuts(d.today.cutsToday);
    final planned = d.todayPlan.fold<double>(0, (n, p) => n + p.today);
    return Row(
      spacing: 10,
      children: [
        for (final (key, icon, value, label) in [
          ('dash-ask', Icons.flag_outlined, ask, S.dashAsk.t),
          (
            'dash-handed',
            Icons.check_circle_outline,
            '${d.cutsHandedToday}',
            S.dashHanded.t,
          ),
          (
            'dash-worked',
            Icons.timer_outlined,
            formatWorked(d.workedToday),
            S.dashWorked.t,
          ),
        ])
          Expanded(
            // Today's time opens the day in the statistics' work-time
            // card (유저 2026-11-30).
            child: _tap(
              key == 'dash-worked' ? widget.onWorked : null,
              Panel(
                key: Key(key),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: _tile(
                  context,
                  icon,
                  value,
                  label,
                  // Under today's ask, small: what the estimate plans.
                  note: key == 'dash-ask' && d.todayPlan.isNotEmpty
                      ? '${S.dashPlanned.t} ${_cuts(planned)}'
                      : null,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// [child] pressed runs [onTap], when there is one.
  static Widget _tap(VoidCallback? onTap, Widget child) => onTap == null
      ? child
      : InkWell(
          key: const Key('dash-worked-open'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: child,
        );

  /// 3, or 2.5: a count of cuts as the dashboard writes it.
  static String _cuts(double n) =>
      n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(1);

  Widget _tile(
    BuildContext context,
    IconData icon,
    String value,
    String l, {
    String? note,
  }) {
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 2,
      children: [
        Row(
          spacing: 4,
          children: [
            Icon(icon, size: 14, color: c.muted),
            Flexible(
              child: FitText(l, style: TextStyle(fontSize: 12, color: c.muted)),
            ),
          ],
        ),
        FitText(
          value,
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        // A small line under the figure, kept on every tile so the three
        // stand one height.
        SizedBox(
          height: 16,
          child: FitText(
            note ?? '',
            key: note == null ? null : const Key('dash-ask-planned'),
            style: TextStyle(fontSize: 12, color: c.muted),
          ),
        ),
      ],
    );
  }

  /// A card of the dashboard: an icon and title, then its lines.
  Widget _card(
    BuildContext context, {
    required String key,
    required IconData icon,
    required String title,
    required List<Widget> children,
  }) {
    final c = AppColors.of(context);
    return Panel(
      key: Key(key),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          Row(
            spacing: 6,
            children: [
              Icon(icon, size: 16, color: c.muted),
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: c.muted,
                ),
              ),
            ],
          ),
          ...children,
        ],
      ),
    );
  }

  static const _bold = TextStyle(fontWeight: FontWeight.w700);
  static const _figures = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
  );

  // Figure columns are as wide as their widest entry in the card
  // ([widestText]): lined up, never squeezed with room to spare; the
  // card's name gives way first, and only when the figures would take
  // more than [_figureShare] of a line do they give way too.

  static const _figureShare = 0.55;

  /// The widest entry of each column of [lines]' figures.
  List<double> _wants(BuildContext context, List<List<_Figure>> lines) => [
    for (var i = 0; i < (lines.isEmpty ? 0 : lines.first.length); i++)
      widestText(context, [
        for (final l in lines) l[i].text,
      ], lines.first[i].style),
  ];

  Widget _dueSoon(BuildContext context, Dashboard d) {
    final c = AppColors.of(context);
    final red = Theme.of(context).colorScheme.error;
    // Cuts left, per day, D-n.
    final lines = [
      for (final due in d.dueSoon)
        <_Figure>[
          (
            text: '${due.remaining} cut',
            style: TextStyle(color: c.muted),
            key: null,
          ),
          (
            text: perDayText(due.pace),
            style: TextStyle(color: c.muted),
            key: null,
          ),
          (
            text: dueDaysText(due.daysLeft),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: due.late ? red : null,
            ),
            key: Key('dash-due-days-${due.group.key}'),
          ),
        ],
    ];
    final wants = _wants(context, lines);
    return _card(
      context,
      key: 'dash-due',
      icon: Icons.schedule,
      title: S.dashDue.t,
      children: [
        for (final (i, due) in d.dueSoon.indexed)
          _unitLine(context, 'dash-due', due.group, lines[i], wants),
      ],
    );
  }

  /// The cards today's stretches of the user's own estimate fall on:
  /// each with today's share, its cuts left and when the stretch ends.
  Widget _todayPlan(BuildContext context, Dashboard d) {
    final c = AppColors.of(context);
    final lines = [
      for (final p in d.todayPlan)
        <_Figure>[
          (
            text: '${_cuts(p.today)} cut',
            style: _bold,
            key: Key('dash-plan-today-${p.group.key}'),
          ),
          (
            text: '/ ${p.remaining}',
            style: TextStyle(color: c.muted),
            key: null,
          ),
          (
            text: '~ ${formatDate(p.spanEnd)}',
            style: TextStyle(color: c.muted),
            key: null,
          ),
        ],
    ];
    final wants = _wants(context, lines);
    return _card(
      context,
      key: 'dash-plan',
      icon: Icons.event_note_outlined,
      title: S.dashTodayPlan.t,
      children: [
        for (final (i, p) in d.todayPlan.indexed)
          _unitLine(context, 'dash-plan', p.group, lines[i], wants),
      ],
    );
  }

  /// One card's line on the dashboard ([kind] keys it): its client, stage
  /// colour and name, then [figures], on one line on every screen (the
  /// name squeezes; 유저 2026-11-29). A tap opens the card on the list.
  Widget _unitLine(
    BuildContext context,
    String kind,
    PartGroup g,
    List<_Figure> figures,
    List<double> wants,
  ) {
    final k = g.key;
    final words = Row(
      key: Key('$kind-name-$k'),
      spacing: 8,
      children: [
        Dot(stageColor(g.stageName)),
        Expanded(
          child: FitText('${g.workTitle} ${g.episodeNumber} · ${unitTitle(g)}'),
        ),
      ],
    );
    // The client's colour is a band at the row's left edge (유저
    // 2026-12-01: no letter square); its name on hover.
    final tag = widget.clientOf?.call(g);
    final name = Tooltip(
      message: tag?.name ?? '',
      child: ColorBand(color: tag?.color, radius: 0, child: words),
    );
    return InkWell(
      key: Key('$kind-$k'),
      onTap: widget.onOpen == null ? null : () => widget.onOpen!(g),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: LayoutBuilder(
          builder: (context, box) {
            final widths = fitColumns(
              wants,
              box.maxWidth * _figureShare - 8 * figures.length,
            );
            return Row(
              spacing: 8,
              children: [
                Expanded(child: name),
                for (final (i, f) in figures.indexed)
                  SizedBox(
                    key: f.key,
                    width: widths[i],
                    child: FitText(
                      f.text,
                      textAlign: TextAlign.right,
                      style: f.style,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Today's and tomorrow's events and holidays, by day, all-day first.
  Widget _agenda(BuildContext context, Dashboard d) {
    final c = AppColors.of(context);
    final day = DateTime(d.day.year, d.day.month, d.day.day);
    String when(DateTime t) =>
        DateTime(t.year, t.month, t.day) == day ? S.today.t : S.tomorrow.t;
    String clock(int m) => '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}';
    final lines =
        <(DateTime, int, String, String, String, Color?)>[
          for (final h in d.holidays)
            (h.date, -1, when(h.date), '', h.name, c.restDay),
          for (final e in d.events)
            (
              e.date,
              e.timeMinutes ?? -1,
              when(e.date),
              e.timeMinutes == null ? '' : clock(e.timeMinutes!),
              [e.title, ?e.card].join(' · '),
              e.rest ? c.restDay : null,
            ),
        ]..sort((a, b) {
          final k = DateTime(
            a.$1.year,
            a.$1.month,
            a.$1.day,
          ).compareTo(DateTime(b.$1.year, b.$1.month, b.$1.day));
          return k != 0 ? k : a.$2.compareTo(b.$2);
        });
    final dayWidth = widestText(context, [
      for (final l in lines) l.$3,
    ], const TextStyle(fontSize: 12));
    final timeWidth = widestText(context, [
      for (final l in lines) l.$4,
    ], _figures);
    return _card(
      context,
      key: 'dash-agenda',
      icon: Icons.event_outlined,
      title: S.dashAgenda.t,
      children: [
        for (final (_, _, day, time, title, color) in lines)
          _agendaLine(
            context,
            (day: day, time: time, title: title, color: color),
            dayWidth,
            timeWidth,
          ),
      ],
    );
  }

  Widget _agendaLine(
    BuildContext context,
    ({String day, String time, String title, Color? color}) l,
    double dayWidth,
    double timeWidth,
  ) {
    final c = AppColors.of(context);
    return SizedBox(
      height: 30,
      child: Row(
        spacing: 8,
        children: [
          SizedBox(
            width: dayWidth,
            child: FitText(
              l.day,
              style: TextStyle(fontSize: 12, color: c.muted),
            ),
          ),
          SizedBox(
            width: timeWidth,
            child: FitText(l.time, style: _figures),
          ),
          Expanded(
            child: FitText(l.title, style: TextStyle(color: l.color)),
          ),
        ],
      ),
    );
  }

  /// Late, retakes, on hold: each a count, shown when there are any.
  Widget _attention(BuildContext context, Dashboard d) {
    final c = AppColors.of(context);
    final red = Theme.of(context).colorScheme.error;
    return _card(
      context,
      key: 'dash-attention',
      icon: Icons.warning_amber_rounded,
      title: S.dashAttention.t,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            if (d.late > 0)
              _count(
                'dash-late',
                Icons.error_outline,
                S.lateN.f({'n': d.late}),
                red,
              ),
            if (d.retakeCuts > 0)
              _count(
                'dash-retake',
                Icons.replay,
                '${S.stRetake.t} ${d.retakeCuts}',
                c.retake,
              ),
            if (d.waiting > 0)
              _count(
                'dash-waiting',
                Icons.pause_circle_outline,
                '${S.hold.t} ${d.waiting}',
                c.muted,
              ),
          ],
        ),
      ],
    );
  }

  Widget _count(String key, IconData icon, String text, Color color) => Row(
    key: Key(key),
    mainAxisSize: MainAxisSize.min,
    spacing: 4,
    children: [
      Icon(icon, size: 16, color: color),
      Text(
        text,
        style: TextStyle(color: color, fontWeight: FontWeight.w700),
      ),
    ],
  );

  /// This week so far against the whole week before: cuts handed in and
  /// timer time, each with an arrow.
  Widget _week(BuildContext context, Dashboard d) {
    final c = AppColors.of(context);
    final a = d.thisWeek;
    final b = d.lastWeek;
    final beforeWidth = widestText(context, [
      '${b.handed} cut',
      formatWorked(b.worked),
    ], const TextStyle(fontSize: 12));
    Widget line(
      String key,
      String label,
      String now,
      String before,
      int diff,
    ) => SizedBox(
      key: Key(key),
      height: 30,
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: FitText(label, style: TextStyle(color: c.muted)),
          ),
          Text(
            now,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          Icon(
            diff > 0
                ? Icons.arrow_upward
                : (diff < 0 ? Icons.arrow_downward : Icons.remove),
            size: 14,
            color: diff > 0 ? c.good : (diff < 0 ? c.retake : c.faint),
          ),
          SizedBox(
            width: beforeWidth,
            child: FitText(
              before,
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 12, color: c.muted),
            ),
          ),
        ],
      ),
    );
    return _card(
      context,
      key: 'dash-week',
      icon: Icons.date_range_outlined,
      title: S.dashWeek.t,
      children: [
        line(
          'dash-week-cuts',
          S.dashHandedWeek.t,
          '${a.handed} cut',
          '${b.handed} cut',
          a.handed.compareTo(b.handed),
        ),
        line(
          'dash-week-worked',
          S.kWorked.t,
          formatWorked(a.worked),
          formatWorked(b.worked),
          a.worked.compareTo(b.worked),
        ),
      ],
    );
  }
}

/// One figure on a card's line: its words, style and key.
typedef _Figure = ({String text, TextStyle style, Key? key});
