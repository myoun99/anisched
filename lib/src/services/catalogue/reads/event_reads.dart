import 'package:meta/meta.dart';

import '../../../models/card_key.dart';
import '../../../models/holidays.dart';
import '../../../models/progress.dart';
import '../catalogue_db.dart';
import '../values.dart';
import '../work_calendar.dart';

/// Events (유저 2026-11-28), days off and public holidays: what a day is
/// besides its work.
mixin EventReads on CatalogueDb {
  /// Events on the local days from [from] up to (not including) [to],
  /// grouped by episode (null: events on no episode); each list by day,
  /// all-day ones first, then by time. Events of archived episodes are
  /// left out.
  ///
  /// Card events are not here but in [cardEvents].
  Map<int?, List<EventRow>> events({
    required DateTime from,
    required DateTime to,
  }) {
    final out = <int?, List<EventRow>>{};
    for (final e in _events(from, to, cards: false)) {
      (out[e.episodeId] ??= []).add(e);
    }
    return out;
  }

  /// Card events (유저 2026-11-28 정정) on the local days from [from] up
  /// to [to], by card (`PartGroup.key`), ordered as [events]. A collapsed
  /// row finds its cards' events by their keys. Events of archived
  /// episodes, works and parts are left out.
  Map<String, List<EventRow>> cardEvents({
    required DateTime from,
    required DateTime to,
  }) {
    final out = <String, List<EventRow>>{};
    for (final e in _events(from, to, cards: true)) {
      (out[e.card!] ??= []).add(e);
    }
    return out;
  }

  List<EventRow> _events(DateTime from, DateTime to, {required bool cards}) {
    final rows = db.select(
      '''
SELECT ev.id, ev.episode_id, ev.part_id, ev.stage_id, ev.day, ev.time_min,
       ev.title, ev.note, ev.rest, st.kind
FROM events ev LEFT JOIN episodes e ON e.id = ev.episode_id
LEFT JOIN work_stages st ON st.id = ev.stage_id
LEFT JOIN works w ON w.id = e.work_id
LEFT JOIN parts p ON p.id = ev.part_id
WHERE ev.day >= ?1 AND ev.day < ?2
  AND (ev.stage_id IS NOT NULL) = ?3
  AND (ev.episode_id IS NULL
       OR (e.archived_at IS NULL AND w.archived_at IS NULL))
  AND (p.id IS NULL OR p.archived_at IS NULL)
ORDER BY ev.day, ev.time_min, ev.id;''', // NULL (all day) sorts first
      [dayText(from), dayText(to), if (cards) 1 else 0],
    );
    return [
      for (final r in rows)
        (
          id: r['id'] as int,
          episodeId: r['episode_id'] as int?,
          card: r['stage_id'] == null
              ? null
              : cardKey(
                  stageId: r['stage_id'] as int,
                  partId: r['part_id'] as int?,
                  episodeId: r['episode_id'] as int?,
                  // A part's card is never an item one.
                  items: r['part_id'] == null && r['kind'] == 'item',
                ),
          date: dayOfText(r['day'] as String),
          timeMinutes: r['time_min'] as int?,
          title: r['title'] as String,
          note: r['note'] as String?,
          rest: r['rest'] == 1,
        ),
    ];
  }

  /// The days off (rest events, earliest first), from [from] on when given.
  List<EventRow> restDays({DateTime? from}) => [
    for (final r in db.select(
      'SELECT id, day, title, note FROM events '
      'WHERE rest = 1 AND episode_id IS NULL AND (? IS NULL OR day >= ?) '
      'ORDER BY day, id;',
      [
        if (from == null) null else isoDate(from),
        if (from == null) null else isoDate(from),
      ],
    ))
      (
        id: r['id'] as int,
        episodeId: null,
        card: null,
        date: dayOfText(r['day'] as String),
        timeMinutes: null,
        title: r['title'] as String,
        note: r['note'] as String?,
        rest: true,
      ),
  ];

  /// The user's working days, knowing the days off from [from] on (all of
  /// them when null).
  @protected
  WorkCalendar workCalendar({DateTime? from}) => WorkCalendar(
    dayStartMinutes: settings.dayStartMinutes,
    restWeekdays: settings.restWeekdays,
    daysOff: [for (final e in restDays(from: from)) DaysOff(e.date)],
    isHoliday: settings.restOnHolidays
        ? holidayTest(settings.holidayCountry)
        : null,
  );

  /// [settings.holidayCountry]'s holidays on the local days from [from] up
  /// to (not including) [to] — for showing them; empty for none.
  List<Holiday> holidays({required DateTime from, required DateTime to}) {
    final start = DateTime.utc(from.year, from.month, from.day);
    final end = DateTime.utc(to.year, to.month, to.day);
    final country = settings.holidayCountry;
    return [
      for (var y = start.year; y <= end.year; y++)
        for (final h in holidaysOf(country, y))
          if (!h.date.isBefore(start) && h.date.isBefore(end)) h,
    ];
  }
}
