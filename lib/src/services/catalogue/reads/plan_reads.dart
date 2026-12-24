import 'package:meta/meta.dart';

import '../../../models/progress.dart';
import '../catalogue_db.dart';
import '../values.dart';

/// The work plan's spans (유저 2026-11-29: several per card).
mixin PlanReads on CatalogueDb {
  /// Every plan span of the document, in one read.
  @protected
  PlanSpans planSpans() {
    final spans = PlanSpans._();
    for (final r in db.select(
      'SELECT id, part_id, episode_id, stage_id, task_id, start_at, end_at, '
      'lane FROM plan_spans ORDER BY start_at, id;',
    )) {
      final span = PlanSpan(
        id: r['id'] as int,
        start: utcOf(r['start_at'] as int),
        end: utcOf(r['end_at'] as int),
        lane: r['lane'] as int?,
      );
      if (r['task_id'] case final int task) {
        (spans._tasks[task] ??= []).add(span);
      } else {
        final card = _card(
          r['part_id'] as int?,
          r['episode_id'] as int?,
          r['stage_id'] as int?,
        );
        (spans._cards[card] ??= []).add(span);
      }
    }
    return spans;
  }
}

typedef _Card = ({int? part, int? episode, int? stage});

/// A part × stage; or an episode × stage — its part-less cuts and its
/// items share one plan, so this is not the card's own key.
_Card _card(int? part, int? episode, int? stage) =>
    (part: part, episode: part == null ? episode : null, stage: stage);

/// The plan spans by whose they are, each list by start.
class PlanSpans {
  PlanSpans._();

  final _tasks = <int, List<PlanSpan>>{};
  final _cards = <_Card, List<PlanSpan>>{};

  /// A task's own.
  List<PlanSpan> ofTask(int task) => _tasks[task] ?? const [];

  /// The card's: of [part] × [stage], or without a part of [episode] ×
  /// [stage].
  List<PlanSpan> ofCard({int? part, int? episode, required int stage}) =>
      _cards[_card(part, episode, stage)] ?? const [];
}
