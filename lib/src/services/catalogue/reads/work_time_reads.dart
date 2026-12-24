import '../../../models/card_key.dart';
import '../../../models/catalogue.dart';
import '../../../models/number_style.dart';
import '../../../models/work_time.dart';
import '../interval_rows.dart';
import '../values.dart';
import 'event_reads.dart';

/// The 「작업 시간」 card (유저 2026-11-30): timer time by day, split by
/// stage, work and client, and one day in full.
mixin WorkTimeReads on EventReads {
  /// Timer time for the work days `[from, to)` (local dates), by day and
  /// split by stage, by work and by client at once ([WorkTime]) — the
  /// statistics tab's 「작업 시간」 card (유저 2026-11-30). Days turn at the
  /// day-start setting, as the dashboard's today does; a stretch across
  /// that hour is split between its days.
  ///
  /// Narrowed by [clientId] and [workId] like [stats]: only the time on
  /// that client's or work's live tasks — none of the task-less time.
  /// [workDay] narrows the same way.
  WorkTime workTime({
    required DateTime from,
    required DateTime to,
    int? clientId,
    int? workId,
  }) {
    from = DateTime(from.year, from.month, from.day);
    to = DateTime(to.year, to.month, to.day);
    final dayStart = settings.dayStartMinutes;
    // What each day is, by the charts' rule: off > holiday > rest weekday.
    final rest = settings.restWeekdays;
    final off = {
      for (final e in restDays(from: from))
        DateTime(e.date.year, e.date.month, e.date.day),
    };
    final holidayOf = {
      if (settings.showHolidays)
        for (final hd in holidays(from: from, to: to))
          DateTime(hd.date.year, hd.date.month, hd.date.day): hd.name,
    };
    final days = <DateTime, WorkTimeDay>{};
    for (
      var d = from;
      d.isBefore(to);
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      days[d] = WorkTimeDay(
        d,
        kind: off.contains(d)
            ? WorkDayKind.off
            : holidayOf.containsKey(d)
            ? WorkDayKind.holiday
            : rest.contains(d.weekday)
            ? WorkDayKind.rest
            : WorkDayKind.plain,
        holiday: holidayOf[d],
      );
    }
    final keys = {
      for (final by in WorkTimeBy.values)
        by: <String, ({String label, int? color, Duration total})>{},
    };
    void add(
      WorkTimeDay day,
      WorkTimeBy by,
      String id,
      String label,
      int? color,
      Duration length,
    ) {
      day.split(by).update(id, (v) => v + length, ifAbsent: () => length);
      keys[by]!.update(
        id,
        (k) => (label: k.label, color: k.color, total: k.total + length),
        ifAbsent: () => (label: label, color: color, total: length),
      );
    }

    for (final s in _stretches(
      workDayStart(from, dayStart),
      workDayStart(to, dayStart),
      clientId: clientId,
      workId: workId,
    )) {
      for (final piece in splitByWorkDay(s.start, s.end, dayStart)) {
        final day = days[piece.day];
        if (day == null) continue;
        final length = piece.end.difference(piece.start);
        day.total += length;
        const none = WorkTimeKey.none;
        final stage = s.stageName;
        add(
          day,
          WorkTimeBy.stage,
          stage == null ? none : 'stage:$stage',
          stage ?? '',
          null,
          length,
        );
        add(
          day,
          WorkTimeBy.work,
          s.workId == null ? none : 'work:${s.workId}',
          s.workTitle ?? '',
          s.workColor ?? s.clientColor,
          length,
        );
        add(
          day,
          WorkTimeBy.client,
          s.clientId == null ? none : 'client:${s.clientId}',
          s.clientName ?? '',
          s.clientColor,
          length,
        );
      }
    }
    final goal = settings.dailyGoalMinutes;
    return WorkTime(
      from: from,
      to: to,
      days: days.values.toList(),
      goal: goal == null ? null : Duration(minutes: goal),
      allKeys: {
        for (final MapEntry(key: by, value: found) in keys.entries)
          by: [
            for (final MapEntry(:key, :value) in found.entries)
              WorkTimeKey(
                key,
                value.label,
                color: value.color,
                total: value.total,
              ),
          ]..sort((a, b) => b.total.compareTo(a.total)),
      },
    );
  }

  /// The work day holding [day] (today when null) in full: its stretches
  /// and the time per card ([WorkDayDetail]).
  WorkDayDetail workDay({DateTime? day, int? clientId, int? workId}) {
    final range = dayRange(day ?? clock(), settings.dayStartMinutes);
    final stretches = _stretches(
      range.start,
      range.end,
      clientId: clientId,
      workId: workId,
    );
    final cards =
        <String?, ({String? card, Duration worked, WorkStretch first})>{};
    for (final s in stretches) {
      cards.update(
        s.card,
        (c) => (card: c.card, worked: c.worked + s.length, first: c.first),
        ifAbsent: () => (card: s.card, worked: s.length, first: s),
      );
    }
    final d = range.start;
    return WorkDayDetail(
      day: DateTime(d.year, d.month, d.day),
      start: range.start,
      end: range.end,
      stretches: stretches,
      cards: cards.values.toList()
        ..sort((a, b) {
          if ((a.card == null) != (b.card == null)) {
            return a.card == null ? 1 : -1;
          }
          return b.worked.compareTo(a.worked);
        }),
    );
  }

  /// The timer stretches that touch `[from, to)` (instants), oldest
  /// first, clipped to it, with what each was on. A running timer counts
  /// to now.
  List<WorkStretch> _stretches(
    DateTime from,
    DateTime to, {
    int? clientId,
    int? workId,
  }) {
    final now = clock().toUtc();
    final cutStyle = settings.cutStyle;
    final episodeStyle = settings.episodeStyle;
    final rows = db.select(
      '''
SELECT i.started_at, i.stopped_at, i.task_id, t.stage_id, s.name AS stage,
       w.id AS work_id, w.title, w.color AS work_color,
       cl.id AS client_id, cl.name AS client, cl.color,
       e.id AS episode_id, e.number AS episode, c.part_id,
       c.number AS cut, c.scene, it.id AS item_id, it.label AS item
FROM work_intervals i
LEFT JOIN tasks t ON t.id = i.task_id
LEFT JOIN work_stages s ON s.id = t.stage_id
LEFT JOIN works w ON w.id = s.work_id
LEFT JOIN clients cl ON cl.id = w.client_id
LEFT JOIN cuts c ON c.id = t.cut_id
LEFT JOIN items it ON it.id = t.item_id
LEFT JOIN episodes e ON e.id = COALESCE(c.episode_id, it.episode_id)
WHERE i.started_at < ?1 AND (i.stopped_at IS NULL OR i.stopped_at > ?2)
  AND (?3 IS NULL OR w.client_id = ?3) AND (?4 IS NULL OR w.id = ?4)
  AND (?5 = 0 OR t.id IN (SELECT id FROM live_tasks))
ORDER BY i.started_at, i.id;''',
      [
        msOf(to),
        msOf(from),
        clientId,
        workId,
        if (clientId != null || workId != null) 1 else 0,
      ],
    );
    final a = from.toUtc();
    final b = to.toUtc();
    return [
      for (final r in rows)
        if (clipSpan(
              utcOf(r['started_at'] as int),
              r['stopped_at'] == null ? now : utcOf(r['stopped_at'] as int),
              a,
              b,
            )
            case (final start, final end))
          WorkStretch(
            start: start,
            end: end,
            running: r['stopped_at'] == null,
            taskId: r['task_id'] as int?,
            card: r['stage_id'] == null
                ? null
                : cardKey(
                    stageId: r['stage_id'] as int,
                    partId: r['part_id'] as int?,
                    episodeId: r['episode_id'] as int?,
                    items: r['item_id'] != null,
                  ),
            unitLabel: r['cut'] == null
                ? r['item'] as String?
                : cutShown(r['scene'] as String?, r['cut'] as String, cutStyle),
            stageName: r['stage'] as String?,
            workId: r['work_id'] as int?,
            workTitle: r['title'] as String?,
            workColor: r['work_color'] as int?,
            episodeNumber: r['episode'] == null
                ? null
                : shownNumber(r['episode'] as String, episodeStyle),
            clientId: r['client_id'] as int?,
            clientName: r['client'] as String?,
            clientColor: r['color'] as int?,
          ),
    ];
  }
}
