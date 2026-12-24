/// The catalogue's rows as the pickers, the registration grid and the
/// calendar's day show them. Pure Dart — filled by the services layer.
library;

/// What the registration lists can rename and, when not [CatalogueKind]
/// in use, delete (유저 2026-11-28).
enum CatalogueKind { client, work, episode, part }

/// A client (회사) as the pickers and settings show it. [color] is an ARGB
/// value the user picked (유저 2026-11-28); null shows the default grey.
/// [inUse]: a work has it (archived ones too) — it cannot be
/// deleted. Likewise for [WorkRow], [EpisodeRow] and [PartRow].
typedef ClientRow = ({int id, String name, int? color, bool inUse});

typedef WorkRow = ({
  int id,
  String title,
  int? clientId,

  /// The work's own ARGB colour, null when none is set.
  int? color,
  bool inUse,
});

typedef EpisodeRow = ({int id, String number, String? title, bool inUse});

typedef PartRow = ({
  int id,
  String label,
  int? plannedCutCount,
  int cutCount,
  bool inUse,
});

/// Something on the calendar that is not work (유저 2026-11-28 — 아후레코,
/// a meeting): a day, an optional time of day in minutes, a title and a
/// note. [episodeId] ties it to an episode's timeline rows; null is a
/// global event. A global event with [rest] is a day off (유저
/// 2026-11-28) — the pace skips it like a rest weekday.
///
/// [card] (유저 2026-11-28 정정): the card (`PartGroup.key`) the event
/// belongs to, or null for an episode or global event.
typedef EventRow = ({
  int id,
  int? episodeId,
  String? card,
  DateTime date,
  int? timeMinutes,
  String title,
  String? note,
  bool rest,
});

/// One cut of an episode, as the registration grid shows it. A cut in a
/// shared (겸용) group carries the group's first cut and label; an
/// archived cut (a missing number taken out) is [archived].
typedef CutRow = ({
  int id,
  String number,

  /// The cut's scene (stored value: `1`, `12A`), null without scenes.
  String? scene,
  int? lengthMs,
  int? partId,
  int? sharedHeadCutId,
  String? sharedLabel,
  bool archived,
});
