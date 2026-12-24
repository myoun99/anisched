/// The key of a card on the work and schedule tabs — one place writes it
/// and one place reads it (the SQL of `BoardReads.placesHeld` spells it
/// too; a test holds the two together).
library;

/// The card a unit of [stageId] is on: a part's (`part:P:S`); the cuts of
/// [episodeId] in no part (`nopart:E:S`); or, with [items], the episode's
/// named items (`items:E:S`).
String cardKey({
  required int stageId,
  required int? partId,
  required int? episodeId,
  required bool items,
}) => items
    ? 'items:$episodeId:$stageId'
    : partId == null
    ? 'nopart:$episodeId:$stageId'
    : 'part:$partId:$stageId';

/// The key a single task's own plan goes under.
String taskPlanKey(int taskId) => 'task:$taskId';

/// Where a key points: a part × stage, an episode × stage (its part-less
/// cuts or its items), or one task.
typedef CardPlace = ({int? part, int? episode, int? stage, int? task});

/// Reads a [cardKey] or [taskPlanKey]. Throws [ArgumentError] for
/// anything else.
CardPlace cardPlace(String card) {
  final p = card.split(':');
  int at(int i) => int.parse(p[i]);
  return switch (p.first) {
    'part' when p.length == 3 => (
      part: at(1),
      episode: null,
      stage: at(2),
      task: null,
    ),
    'nopart' || 'items' when p.length == 3 => (
      part: null,
      episode: at(1),
      stage: at(2),
      task: null,
    ),
    'task' when p.length == 2 => (
      part: null,
      episode: null,
      stage: null,
      task: at(1),
    ),
    _ => throw ArgumentError.value(card, 'card', 'not a card key'),
  };
}
