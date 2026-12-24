import '../../../models/card_key.dart';
import '../../../models/progress.dart';
import '../reads/event_reads.dart';
import '../values.dart';
import 'transactions.dart';

/// Events (유저 2026-11-28) and days off.
mixin EventWrites on Transactions, EventReads {
  /// Puts an event on [date] (its local day), at [timeMinutes] past
  /// midnight or all day (null), on [episodeId]'s rows or on none.
  ///
  /// With [card] (a `PartGroup.key`), the event belongs to that card only
  /// (its episode comes from the card; [episodeId] is not needed).
  int addEvent({
    int? episodeId,
    String? card,
    required DateTime date,
    int? timeMinutes,
    required String title,
    String? note,
    bool rest = false,
  }) {
    final place = _eventPlace(episodeId, card);
    _checkEvent(timeMinutes, place.episode, rest);
    db.execute(
      'INSERT INTO events (episode_id, part_id, stage_id, day, time_min, '
      'title, note, rest) VALUES (?, ?, ?, ?, ?, ?, ?, ?);',
      [
        place.episode,
        place.part,
        place.stage,
        dayText(date),
        timeMinutes,
        title,
        note,
        if (rest) 1 else 0,
      ],
    );
    return db.lastInsertRowId;
  }

  /// Rewrites every field of event [id]. Its card stays unless [card]
  /// names another or [episodeId] moves it to another episode (then it is
  /// that episode's event).
  void updateEvent(
    int id, {
    int? episodeId,
    String? card,
    required DateTime date,
    int? timeMinutes,
    required String title,
    String? note,
    bool rest = false,
  }) {
    final place = _eventPlace(episodeId, card);
    _checkEvent(timeMinutes, place.episode, rest);
    db.execute(
      '''
UPDATE events SET
  part_id = CASE WHEN ?2 THEN ?3 WHEN episode_id IS ?1 THEN part_id END,
  stage_id = CASE WHEN ?2 THEN ?4 WHEN episode_id IS ?1 THEN stage_id END,
  episode_id = ?1, day = ?5, time_min = ?6, title = ?7, note = ?8, rest = ?9
WHERE id = ?10;''',
      [
        place.episode,
        if (card != null) 1 else 0,
        place.part,
        place.stage,
        dayText(date),
        timeMinutes,
        title,
        note,
        if (rest) 1 else 0,
        id,
      ],
    );
  }

  void deleteEvent(int id) =>
      db.execute('DELETE FROM events WHERE id = ?;', [id]);

  /// Days off from [start] to [end] (one day when null): one rest event
  /// per local day, all named [title] (empty: the view's own word).
  /// Answers their ids.
  List<int> addRestDays(DateTime start, {DateTime? end, String title = ''}) {
    final r = DaysOff(start, end);
    return transaction(
      () => [
        for (
          var d = r.start;
          !d.isAfter(r.end);
          d = d.add(const Duration(days: 1))
        )
          addEvent(date: d, title: title, rest: true),
      ],
    );
  }

  /// Where an event goes: the card's episode, part and stage, or just
  /// [episodeId]. Only part × stage and part-less cards take events.
  ({int? episode, int? part, int? stage}) _eventPlace(
    int? episodeId,
    String? card,
  ) {
    if (card == null) return (episode: episodeId, part: null, stage: null);
    final at = cardPlace(card);
    if (at.task != null) {
      throw ArgumentError.value(card, 'card', 'not a part or episode card');
    }
    var episode = at.episode;
    if (at.part case final part?) {
      final row = db.select('SELECT episode_id FROM parts WHERE id = ?;', [
        part,
      ]);
      if (row.isEmpty) throw ArgumentError.value(card, 'card', 'no part');
      episode = row.first['episode_id'] as int;
    }
    if (episodeId != null && episodeId != episode) {
      throw ArgumentError('Card $card is not on episode $episodeId.');
    }
    return (episode: episode, part: at.part, stage: at.stage);
  }

  static void _checkEvent(int? minutes, int? episodeId, bool rest) {
    if (minutes != null) {
      RangeError.checkValueInInterval(minutes, 0, 24 * 60 - 1, 'timeMinutes');
    }
    if (rest && episodeId != null) {
      throw ArgumentError('A day off is an event of no episode.');
    }
  }
}
