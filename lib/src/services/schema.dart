import 'dart:convert';

import 'package:sqlite3/common.dart';

/// One forward-only schema step. [version] is the `user_version` the
/// database has after [apply] runs.
class Migration {
  const Migration(this.version, this.apply, {this.rebuildsTables = false});

  final int version;
  final void Function(CommonDatabase db) apply;

  /// The step rebuilds tables that others refer to: foreign keys are off
  /// while it runs (else dropping the old table would delete or cascade
  /// into the rows that refer to it), and checked whole before it commits
  /// — [migrate].
  final bool rebuildsTables;
}

/// Every migration, oldest first. Append only — never edit a shipped step;
/// a fix is a new step. Versions must be 1, 2, 3, … with no gaps.
///
/// v1: timer intervals. v2: the work catalogue (clients, works, stages,
/// episodes, cuts, storyboards, rates, tasks, retakes). v3: parts with
/// per-stage deadlines, settings, and timer intervals linked to tasks.
/// v4: editable stage presets that new works copy. v5: a work's own
/// seconds rounding. v6: the user's own plan (start/end) beside the
/// production deadline, and a work's default rate unit. v7: days off.
/// v8: the live_tasks view (archiving hides everything beneath). v9: the
/// production kickoff date and the user's own order of schedule units.
/// v10: role presets, pinned calendar lanes, shared-cut links and a work's
/// cut-number format.
final List<Migration> migrations = [
  Migration(1, (db) {
    db.execute('''
CREATE TABLE work_intervals (
  id INTEGER PRIMARY KEY,
  started_at INTEGER NOT NULL,
  stopped_at INTEGER,
  CHECK (stopped_at IS NULL OR stopped_at >= started_at)
);''');
    db.execute(
      'CREATE INDEX work_intervals_started ON work_intervals(started_at);',
    );
  }),
  const Migration(2, _v2Catalogue),
  const Migration(3, _v3PartsAndSettings),
  const Migration(4, _v4StagePresets),
  const Migration(5, _v5WorkRounding),
  const Migration(6, _v6PlansAndDefaultUnit),
  const Migration(7, _v7DaysOff),
  const Migration(8, _v8LiveTasks),
  const Migration(9, _v9KickoffAndOrder),
  const Migration(10, _v10RolesPinsSharedCuts),
  const Migration(11, _v11SubmittedDue),
  const Migration(12, _v12DueRevisionsAndWaits),
  const Migration(13, _v13HandedOff),
  const Migration(14, _v14DoneBeforeSubmitted),
  const Migration(15, _v15NumberStylesAndRanks),
  const Migration(16, _v16NumbersAsValues),
  const Migration(17, _v17ColorsAndEvents),
  const Migration(18, _v18DaysOffAreEvents),
  const Migration(19, _v19CardEvents),
  const Migration(20, _v20NumbersAsValuesAgain),
  const Migration(21, _v21CutOrder),
  const Migration(22, _v22DoneIsSubmitted),
  const Migration(23, _v23PlanSpans),
  const Migration(24, _v24SeedKeys),
  const Migration(25, _v25Items),
  const Migration(26, _v26Scenes),
  const Migration(27, _v27WorkColor),
  const Migration(28, _v28NoMoney, rebuildsTables: true),
  const Migration(29, _v29ChangedAtAndDevices),
];

/// The tables of v28, for v29's new column.
const _v28Tables = [
  'clients',
  'cuts',
  'due_revisions',
  'episodes',
  'events',
  'group_order',
  'items',
  'lane_pins',
  'part_stage_dues',
  'part_stage_kickoffs',
  'part_stage_plans',
  'part_stage_waits',
  'parts',
  'plan_spans',
  'retakes',
  'role_stages',
  'roles',
  'settings',
  'stage_preset_items',
  'stage_presets',
  'tasks',
  'work_intervals',
  'work_stages',
  'works',
];

/// 유저 2026-12-02: several devices edit one document and their edits are
/// merged, not overwritten. Every row gets `changed_at` — when it was last
/// changed, stamped at save on the rows changed since the last one (a
/// later change wins a cell both devices changed). Rows never changed
/// since keep nothing (an added column costs an old row no bytes).
/// `devices`: one row per device that saved the document — its name,
/// platform and last edit and save — overwritten, not a history.
void _v29ChangedAtAndDevices(CommonDatabase db) {
  for (final t in _v28Tables) {
    db.execute('ALTER TABLE "$t" ADD COLUMN changed_at INTEGER;');
  }
  db.execute('''
CREATE TABLE devices (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  platform TEXT NOT NULL,
  edited_at INTEGER,
  saved_at INTEGER NOT NULL,
  changed_at INTEGER
);''');
}

/// 유저 2026-11-28: done and submitted swap roles. **done** = the work is
/// finished, still in hand; **submitted** = handed to production, out of
/// hand. Under the old meaning both 'submitted' and 'done' (checked OK)
/// had left the user's hands, so both become 'submitted'; the work was
/// finished by the hand-in at the latest, so `done_at` becomes the first
/// hand-in.
///
/// Stage names become 「work/checker」 (Anicel's colour-label axes, 「수정」
/// dropped: 「LO 작감 수정」 → 「LO/작감」) in works, presets and roles; the
/// default preset gains 동화 · 동화/동검 · 시아게 · 시아게/셀검 · 리테이크 ·
/// 캐릭터디자인, and three single-stage roles join.
void _v14DoneBeforeSubmitted(CommonDatabase db) {
  db
    ..execute('''
UPDATE tasks SET status = 'submitted',
  submitted_at = COALESCE(submitted_at, done_at),
  done_at = COALESCE(submitted_at, done_at)
WHERE status IN ('submitted', 'done');''')
    ..execute('''
UPDATE tasks SET done_at = COALESCE(submitted_at, done_at)
WHERE status = 'retake' AND submitted_at IS NOT NULL;''');
  // Literal copies so this step never changes once shipped.
  const renames = {
    '콘티 체크': '콘티/감독',
    'LO 연출 수정': 'LO/연출',
    'LO 작감 수정': 'LO/작감',
    'LO 총작감 수정': 'LO/총작감',
    '원화 연출 수정': '원화/연출',
    '원화 작감 수정': '원화/작감',
    '원화 총작감 수정': '원화/총작감',
  };
  for (final MapEntry(key: old, value: now) in renames.entries) {
    db
      ..execute('UPDATE work_stages SET name = ? WHERE name = ?;', [now, old])
      ..execute('UPDATE stage_preset_items SET name = ? WHERE name = ?;', [
        now,
        old,
      ])
      ..execute('UPDATE role_stages SET stage_name = ? WHERE stage_name = ?;', [
        now,
        old,
      ]);
  }
  // Appended to the default preset where missing, so works already made
  // keep their stage lists; the user reorders the preset as they like.
  final preset = db.select(
    "SELECT id FROM stage_presets WHERE name = '기본' ORDER BY id LIMIT 1;",
  );
  if (preset.isNotEmpty) {
    final id = preset.first['id'] as int;
    const added = ['동화', '동화/동검', '시아게', '시아게/셀검', '리테이크', '캐릭터디자인'];
    for (final name in added) {
      db.execute(
        '''
INSERT INTO stage_preset_items (preset_id, name, position)
SELECT ?1, ?2, COALESCE(MAX(position), -1) + 1 FROM stage_preset_items
WHERE preset_id = ?1
  AND NOT EXISTS (SELECT 1 FROM stage_preset_items
                  WHERE preset_id = ?1 AND name = ?2);''',
        [id, name],
      );
    }
  }
  final start =
      db
              .select('SELECT COALESCE(MAX(position), -1) + 1 AS p FROM roles;')
              .first['p']
          as int;
  const roles = [
    ('동화', ['동화']),
    ('시아게', ['시아게']),
    ('캐릭터디자인', ['캐릭터디자인']),
  ];
  for (var i = 0; i < roles.length; i++) {
    db.execute('INSERT INTO roles (name, position) VALUES (?, ?);', [
      roles[i].$1,
      start + i,
    ]);
    final role = db.lastInsertRowId;
    for (var j = 0; j < roles[i].$2.length; j++) {
      db.execute(
        'INSERT INTO role_stages (role_id, stage_name, position) '
        'VALUES (?, ?, ?);',
        [role, roles[i].$2[j], j],
      );
    }
  }
}

/// 유저 2026-11-28: cut and episode numbers are written one way for the
/// whole document (settings `cut_style` · `episode_style`), so the
/// per-work cut format goes. The document keeps the format its works use
/// most (ties: the newest work's); none of them, or the default, writes
/// nothing. And more ranks from Anicel's checker axis.
void _v15NumberStylesAndRanks(CommonDatabase db) {
  final used = db.select('''
SELECT cut_prefix, cut_digits FROM works
GROUP BY cut_prefix, cut_digits
ORDER BY COUNT(*) DESC, MAX(id) DESC LIMIT 1;''');
  if (used.isNotEmpty) {
    final prefix = used.first['cut_prefix'] as String;
    final digits = used.first['cut_digits'] as int;
    if (prefix != 'C' || digits != 3) {
      db.execute(
        "INSERT OR REPLACE INTO settings (key, value) VALUES ('cut_style', ?);",
        [
          jsonEncode({'prefix': prefix, 'digits': digits}),
        ],
      );
    }
  }
  db
    ..execute('ALTER TABLE works DROP COLUMN cut_prefix;')
    ..execute('ALTER TABLE works DROP COLUMN cut_digits;');

  // Seeded with a literal copy so this step never changes once shipped.
  final start =
      db
              .select('SELECT COALESCE(MAX(position) + 1, 0) AS p FROM roles;')
              .first['p']
          as int;
  const roles = [
    ('감독', ['콘티/감독']),
    ('총감독', ['콘티/총감독']),
    ('액션작감', ['LO/액션', '원화/액션']),
    ('동화검사', ['동화/동검']),
    ('셀검사', ['시아게/셀검']),
    ('러프원', ['러프원']),
  ];
  for (var i = 0; i < roles.length; i++) {
    db.execute('INSERT INTO roles (name, position) VALUES (?, ?);', [
      roles[i].$1,
      start + i,
    ]);
    final role = db.lastInsertRowId;
    for (var j = 0; j < roles[i].$2.length; j++) {
      db.execute(
        'INSERT INTO role_stages (role_id, stage_name, position) '
        'VALUES (?, ?, ?);',
        [role, roles[i].$2[j], j],
      );
    }
  }
}

/// 유저 2026-11-28: one cut order everywhere — numbers by value (7 < 12 <
/// 12A < 13), then names that are not numbers in the order they were added
/// (their keys tie; the cut id follows). The rule of
/// `models/number_style.dart`'s `cutSortKey` at this version.
/// 유저 2026-11-29: a card's work plan is **several spans**, each its own
/// bar on the work tab. A span belongs to a part × stage card (`part_id`,
/// `stage_id`), to the part-less cuts of an episode × stage (`episode_id`,
/// `stage_id`), or to one task (`task_id`: a storyboard, or a cut's own
/// plan inside its card); `lane` is its pinned line, NULL to place it
/// automatically. Every span has both ends.
///
/// The existing plans become one span each, a missing end taken from the
/// kickoff or the deadline as the work bar showed it (a plan with neither
/// stays out); its card's lane pin moves onto the span. The part-less
/// cuts' own plans, which the card showed as one bar from the earliest
/// start to the latest end, become that one card span.
/// `part_stage_plans` and the tasks' `plan_*` columns stay, unused.
/// 유저 2026-12-01: no pay in the app — it is for checking the schedule.
/// Rates (`episode_rates`, a task's own `rate_*`), paid retakes' amounts
/// (`retakes.paid` · `amount`), a work's currency, rate unit and seconds
/// rounding, a client's closing day and the document's seconds rounding
/// all go, with what they held. What stays: cut lengths, retakes (their
/// takes and dates), timer time.
///
/// `tasks` and `retakes` have checks across those columns, so they are
/// rebuilt (foreign keys off for the step — [Migration.rebuildsTables]);
/// the other columns are dropped. One transaction: a failure leaves the
/// document as it was.
void _v28NoMoney(CommonDatabase db) {
  _withViewsAside(db, () {
    _rebuild(
      db,
      'tasks',
      '''
CREATE TABLE tasks (
  id INTEGER PRIMARY KEY,
  stage_id INTEGER NOT NULL REFERENCES work_stages(id),
  cut_id INTEGER REFERENCES cuts(id),
  item_id INTEGER REFERENCES items(id),
  status TEXT NOT NULL DEFAULT 'received' CHECK (status IN
    ('received', 'in_progress', 'submitted', 'retake', 'done')),
  received_at INTEGER,
  due_at INTEGER,
  submitted_at INTEGER,
  done_at INTEGER,
  note TEXT,
  archived_at INTEGER,
  plan_start_at INTEGER,
  plan_end_at INTEGER,
  kickoff_at INTEGER,
  submitted_due_at INTEGER,
  wait_state INTEGER CHECK (wait_state IN (0, 1)),
  wait_reason TEXT,
  wait_until INTEGER,
  wait_since INTEGER,
  handed_off_at INTEGER,
  handed_off_note TEXT,
  CHECK ((cut_id IS NULL) <> (item_id IS NULL))
)''',
      const [
        'id', 'stage_id', 'cut_id', 'item_id', 'status', 'received_at', //
        'due_at', 'submitted_at', 'done_at', 'note', 'archived_at',
        'plan_start_at', 'plan_end_at', 'kickoff_at', 'submitted_due_at',
        'wait_state', 'wait_reason', 'wait_until', 'wait_since',
        'handed_off_at', 'handed_off_note',
      ],
    );
    _rebuild(
      db,
      'retakes',
      '''
CREATE TABLE retakes (
  id INTEGER PRIMARY KEY,
  task_id INTEGER NOT NULL REFERENCES tasks(id),
  take INTEGER NOT NULL CHECK (take >= 2),
  received_at INTEGER,
  due_at INTEGER,
  submitted_at INTEGER,
  note TEXT,
  UNIQUE (task_id, take)
)''',
      const [
        'id', 'task_id', 'take', 'received_at', 'due_at', 'submitted_at', //
        'note',
      ],
    );
    for (final sql in const [
      'DROP TABLE episode_rates;',
      'ALTER TABLE works DROP COLUMN currency;',
      'ALTER TABLE works DROP COLUMN seconds_rounding;',
      'ALTER TABLE works DROP COLUMN default_rate_unit;',
      'ALTER TABLE clients DROP COLUMN closing_day;',
      "DELETE FROM settings WHERE key = 'seconds_rounding';",
    ]) {
      db.execute(sql);
    }
  });
}

/// 유저 2026-11-30: a work may have its own colour — `works.color`, ARGB
/// as `clients.color`; NULL = none (the work shows its client's colour, or
/// the one the UI assigns).
void _v27WorkColor(CommonDatabase db) {
  db.execute('ALTER TABLE works ADD COLUMN color INTEGER;');
}

/// 유저 2026-11-29: scenes (신). A work that numbers its cuts by scene —
/// `S1 C001`, `S2 C001`, every scene from 1 again — turns scenes on
/// (`works.scenes`); its cuts carry their scene (`cuts.scene`, the value
/// as for numbers: `S12a` → `12A`; NULL = no scene). A cut is its scene
/// and number: the live-number index takes the scene in. Works without
/// scenes are as before.
void _v26Scenes(CommonDatabase db) {
  for (final sql in const [
    'ALTER TABLE works ADD COLUMN scenes INTEGER NOT NULL DEFAULT 0 '
        'CHECK (scenes IN (0, 1));',
    'ALTER TABLE cuts ADD COLUMN scene TEXT;',
    'DROP INDEX cuts_live_number;',
    '''
CREATE UNIQUE INDEX cuts_live_number
  ON cuts(episode_id, COALESCE(scene, ''), number)
  WHERE archived_at IS NULL;''',
  ]) {
    db.execute(sql);
  }
}

/// 유저 2026-11-29: work that is not per cut — 콘티 for an episode (one or
/// more: A파트 콘티 · B파트 콘티), 캐릭터디자인 per character — is a list of
/// named **items**. The storyboards become `items`, each of one stage
/// (`stage_id`: a character drawn in two stages is two items) and an order
/// (`sort_key`); `tasks.storyboard_id` becomes `item_id`. A stage says
/// which way its work is registered (`work_stages.kind`: `cut` or `item`);
/// 콘티, 캐릭터디자인 and every stage that has items are `item`.
///
/// An item task's card is its episode × stage (`items:<episode>:<stage>`,
/// was one card per storyboard task): the pins and order of those cards,
/// and a storyboard task's own plan spans, move to it.
void _v25Items(CommonDatabase db) {
  db
    ..execute('DROP VIEW live_tasks;')
    ..execute('ALTER TABLE storyboards RENAME TO items;')
    ..execute('ALTER TABLE tasks RENAME COLUMN storyboard_id TO item_id;')
    ..execute(
      'ALTER TABLE items ADD COLUMN stage_id INTEGER '
      'REFERENCES work_stages(id);',
    )
    ..execute("ALTER TABLE items ADD COLUMN sort_key TEXT NOT NULL DEFAULT '';")
    ..execute(
      "ALTER TABLE work_stages ADD COLUMN kind TEXT NOT NULL DEFAULT 'cut' "
      "CHECK (kind IN ('cut', 'item'));",
    );
  // One item per stage: a storyboard with tasks in several stages is
  // copied for the others.
  for (final r in db.select(
    'SELECT id, item_id, stage_id FROM tasks '
    'WHERE item_id IS NOT NULL ORDER BY item_id, id;',
  )) {
    final item = r['item_id'] as int;
    final stage = r['stage_id'] as int;
    final owner = db.select('SELECT stage_id FROM items WHERE id = ?;', [
      item,
    ]).first['stage_id'];
    if (owner == null) {
      db.execute('UPDATE items SET stage_id = ? WHERE id = ?;', [stage, item]);
    } else if (owner != stage) {
      db
        ..execute(
          'INSERT INTO items (episode_id, label, archived_at, stage_id) '
          'SELECT episode_id, label, archived_at, ? FROM items WHERE id = ?;',
          [stage, item],
        )
        ..execute('UPDATE tasks SET item_id = ? WHERE id = ?;', [
          db.lastInsertRowId,
          r['id'],
        ]);
    }
  }
  for (final sql in const [
    "UPDATE items SET sort_key = printf('%010d', id);",
    'CREATE INDEX items_stage ON items(episode_id, stage_id, sort_key);',
    '''
UPDATE work_stages SET kind = 'item'
WHERE name IN ('콘티', '캐릭터디자인')
   OR id IN (SELECT stage_id FROM items WHERE stage_id IS NOT NULL);''',
    // The card of an item task: its episode × stage.
    '''
CREATE TEMP TABLE v25_keys AS
SELECT 'storyboard:' || t.id AS old,
       'items:' || i.episode_id || ':' || t.stage_id AS new
FROM tasks t JOIN items i ON i.id = t.item_id;''',
    '''
INSERT OR IGNORE INTO lane_pins (group_key, lane)
SELECT k.new, p.lane FROM lane_pins p JOIN v25_keys k ON k.old = p.group_key
ORDER BY p.rowid;''',
    'DELETE FROM lane_pins WHERE group_key IN (SELECT old FROM v25_keys);',
    '''
INSERT OR IGNORE INTO group_order (group_key, position)
SELECT k.new, MIN(o.position) FROM group_order o
JOIN v25_keys k ON k.old = o.group_key GROUP BY k.new;''',
    'DELETE FROM group_order WHERE group_key IN (SELECT old FROM v25_keys);',
    'DROP TABLE v25_keys;',
    // A storyboard's own plan spans become its card's.
    '''
UPDATE plan_spans SET
  episode_id = (SELECT i.episode_id FROM tasks t JOIN items i
                ON i.id = t.item_id WHERE t.id = plan_spans.task_id),
  stage_id = (SELECT stage_id FROM tasks WHERE id = plan_spans.task_id),
  task_id = NULL
WHERE task_id IN (SELECT id FROM tasks WHERE item_id IS NOT NULL);''',
    '''
CREATE VIEW live_tasks AS
SELECT t.* FROM tasks t
JOIN work_stages s ON s.id = t.stage_id
JOIN works w ON w.id = s.work_id
LEFT JOIN cuts c ON c.id = t.cut_id
LEFT JOIN items i ON i.id = t.item_id
JOIN episodes e ON e.id = COALESCE(c.episode_id, i.episode_id)
LEFT JOIN parts p ON p.id = c.part_id
WHERE t.archived_at IS NULL AND w.archived_at IS NULL
  AND e.archived_at IS NULL
  AND (c.id IS NULL OR c.archived_at IS NULL)
  AND (i.id IS NULL OR i.archived_at IS NULL)
  AND (p.id IS NULL OR p.archived_at IS NULL);''',
  ]) {
    db.execute(sql);
  }
}

/// 2026-11-29 (관제/UI): the roles and the preset the app seeds are shown
/// in the user's language, not by their stored Korean names. A seeded row
/// carries a key (`seed_key`) the screens name it by; renaming it clears
/// the key, so the user's own name shows as typed. Keys are the stage
/// axes' ids (`models/stage_names.dart`); the preset's is `basic`. A row
/// the user made with a seeded name keeps that name as a key too — the
/// file cannot tell them apart, and it reads the same.
void _v24SeedKeys(CommonDatabase db) {
  db
    ..execute('ALTER TABLE roles ADD COLUMN seed_key TEXT;')
    ..execute('ALTER TABLE stage_presets ADD COLUMN seed_key TEXT;');
  // Literal copies so this step never changes once shipped.
  const roles = {
    '원화': 'key',
    '연출': 'direction',
    '작감': 'animation-director',
    '총작감': 'chief-animation-director',
    '콘티': 'conte',
    '동화': 'inbetween',
    '시아게': 'finish',
    '캐릭터디자인': 'character-design',
    '감독': 'director',
    '총감독': 'chief-director',
    '액션작감': 'action-animation-director',
    '동화검사': 'inbetween-check',
    '셀검사': 'cell-check',
    '러프원': 'rough-key',
  };
  for (final MapEntry(key: name, value: key) in roles.entries) {
    db.execute('UPDATE roles SET seed_key = ? WHERE name = ?;', [key, name]);
  }
  db.execute("UPDATE stage_presets SET seed_key = 'basic' WHERE name = '기본';");
}

void _v23PlanSpans(CommonDatabase db) {
  for (final sql in const [
    '''
CREATE TABLE plan_spans (
  id INTEGER PRIMARY KEY,
  part_id INTEGER REFERENCES parts(id) ON DELETE CASCADE,
  episode_id INTEGER REFERENCES episodes(id) ON DELETE CASCADE,
  stage_id INTEGER REFERENCES work_stages(id) ON DELETE CASCADE,
  task_id INTEGER REFERENCES tasks(id) ON DELETE CASCADE,
  start_at INTEGER NOT NULL,
  end_at INTEGER NOT NULL,
  lane INTEGER CHECK (lane >= 0),
  CHECK (end_at >= start_at),
  CHECK ((task_id IS NULL) = (stage_id IS NOT NULL)),
  CHECK (stage_id IS NULL OR (part_id IS NULL) <> (episode_id IS NULL))
);''',
    'CREATE INDEX plan_spans_part ON plan_spans(part_id, stage_id) '
        'WHERE part_id IS NOT NULL;',
    'CREATE INDEX plan_spans_episode ON plan_spans(episode_id, stage_id) '
        'WHERE episode_id IS NOT NULL;',
    'CREATE INDEX plan_spans_task ON plan_spans(task_id) '
        'WHERE task_id IS NOT NULL;',
    // Part × stage plans.
    '''
INSERT INTO plan_spans (part_id, stage_id, start_at, end_at, lane)
SELECT * FROM (
  SELECT pl.part_id, pl.stage_id,
         COALESCE(pl.start_at, k.kickoff_at) AS s,
         COALESCE(pl.end_at, d.due_at) AS e,
         (SELECT lane FROM lane_pins
          WHERE group_key = 'part:' || pl.part_id || ':' || pl.stage_id)
  FROM part_stage_plans pl
  LEFT JOIN part_stage_kickoffs k
    ON k.part_id = pl.part_id AND k.stage_id = pl.stage_id
  LEFT JOIN part_stage_dues d
    ON d.part_id = pl.part_id AND d.stage_id = pl.stage_id
) WHERE s IS NOT NULL AND e IS NOT NULL AND e >= s;''',
    // A storyboard's plan, and a cut's own plan inside its part.
    '''
INSERT INTO plan_spans (task_id, start_at, end_at, lane)
SELECT * FROM (
  SELECT t.id,
         COALESCE(t.plan_start_at, pl.start_at, t.kickoff_at, k.kickoff_at)
           AS s,
         COALESCE(t.plan_end_at, pl.end_at, t.due_at, d.due_at) AS e,
         CASE WHEN t.storyboard_id IS NOT NULL THEN
           (SELECT lane FROM lane_pins WHERE group_key = 'storyboard:' || t.id)
         END
  FROM tasks t
  LEFT JOIN cuts c ON c.id = t.cut_id
  LEFT JOIN part_stage_plans pl
    ON pl.part_id = c.part_id AND pl.stage_id = t.stage_id
  LEFT JOIN part_stage_kickoffs k
    ON k.part_id = c.part_id AND k.stage_id = t.stage_id
  LEFT JOIN part_stage_dues d
    ON d.part_id = c.part_id AND d.stage_id = t.stage_id
  WHERE (t.plan_start_at IS NOT NULL OR t.plan_end_at IS NOT NULL)
    AND (t.storyboard_id IS NOT NULL OR c.part_id IS NOT NULL)
) WHERE s IS NOT NULL AND e IS NOT NULL AND e >= s;''',
    // The part-less cuts of an episode × stage: one card span.
    '''
INSERT INTO plan_spans (episode_id, stage_id, start_at, end_at, lane)
SELECT * FROM (
  SELECT c.episode_id, t.stage_id,
         MIN(COALESCE(t.plan_start_at, t.kickoff_at)) AS s,
         MAX(COALESCE(t.plan_end_at, t.due_at)) AS e,
         (SELECT lane FROM lane_pins
          WHERE group_key = 'nopart:' || c.episode_id || ':' || t.stage_id)
  FROM tasks t JOIN cuts c ON c.id = t.cut_id
  WHERE c.part_id IS NULL
    AND (t.plan_start_at IS NOT NULL OR t.plan_end_at IS NOT NULL)
  GROUP BY c.episode_id, t.stage_id
) WHERE s IS NOT NULL AND e IS NOT NULL AND e >= s;''',
  ]) {
    db.execute(sql);
  }
}

/// 2026-11-28 유저: 완료와 제출 합침 — the statuses are received · in
/// progress · submitted · retake. A task left at 'done' (finished, not
/// yet handed in) becomes 'submitted': its hand-in is when it was done
/// (else when it was received), the deadline then in force is today's,
/// and a timer still running on it stops, as at any hand-in. `done_at`
/// stays in the table, no longer read or written.
void _v22DoneIsSubmitted(CommonDatabase db) {
  db
    ..execute('''
UPDATE tasks SET submitted_due_at =
  (SELECT due_at FROM task_dues WHERE task_id = tasks.id)
WHERE status = 'done' AND submitted_at IS NULL;''')
    ..execute('''
UPDATE work_intervals
SET stopped_at = MAX(CAST(strftime('%s', 'now') AS INTEGER) * 1000, started_at)
WHERE stopped_at IS NULL
  AND task_id IN (SELECT id FROM tasks WHERE status = 'done');''')
    ..execute('''
UPDATE tasks SET status = 'submitted',
  submitted_at = COALESCE(submitted_at, done_at, received_at)
WHERE status = 'done';''');
}

void _v21CutOrder(CommonDatabase db) {
  // A literal copy of the rule, so this step never changes once shipped.
  final value = RegExp(r'^(0|[1-9]\d{0,8})([A-Z]*)$');
  for (final r in db.select('SELECT id, number FROM cuts;')) {
    final m = value.firstMatch(r['number'] as String);
    final key = m == null ? '1' : '0${m[1]!.padLeft(10, '0')}${m[2]}';
    db.execute('UPDATE cuts SET sort_key = ? WHERE id = ?;', [key, r['id']]);
  }
}

/// 유저 2026-11-28 (bug): numbers typed with another prefix than the
/// style's (`C012` under a `#` style), with spaces, or before v16 reached
/// the store as typed, so `C012` and `12` were two cuts. Every cut and
/// episode number goes to its value by the rule of
/// `models/number_style.dart` at this version. Where two live rows of one
/// episode (or work) would share a value, both keep their names — they are
/// not merged silently — and the clash is recorded in the setting
/// `number_clashes` (JSON: kind, id, number, value) for the app to show.
void _v20NumbersAsValuesAgain(CommonDatabase db) {
  String prefixOf(String key, String fallback) {
    final rows = db.select('SELECT value FROM settings WHERE key = ?;', [key]);
    if (rows.isEmpty) return fallback;
    final m = jsonDecode(rows.first['value'] as String);
    return m is Map && m['prefix'] is String ? m['prefix'] as String : fallback;
  }

  // A literal copy of the rule, so this step never changes once shipped.
  final typedValue = RegExp(r'^0*(\d{1,9})([A-Za-z]*)$');
  String? valueOf(String typed, String prefix) {
    var t = typed.replaceAll(RegExp(r'\s+'), '');
    for (final p in {prefix, 'C', '#'}) {
      if (p.isEmpty || t.length <= p.length) continue;
      if (t.substring(0, p.length).toLowerCase() != p.toLowerCase()) continue;
      final rest = t.substring(p.length);
      if (typedValue.hasMatch(rest)) {
        t = rest;
        break;
      }
    }
    final m = typedValue.firstMatch(t);
    return m == null ? null : '${int.parse(m[1]!)}${m[2]!.toUpperCase()}';
  }

  String sortKey(String label) => label.trim().toLowerCase().replaceAllMapped(
    RegExp(r'\d+'),
    (m) => m[0]!.replaceFirst(RegExp('^0+(?=.)'), '').padLeft(10, '0'),
  );

  final clashes = <Map<String, Object?>>[];
  void convert(String table, String parent, String prefix, String kind) {
    final rows = db.select(
      'SELECT id, $parent AS p, number, archived_at IS NULL AS live '
      'FROM $table;',
    );
    final liveCount = <(int, String), int>{};
    final values = <int, String?>{};
    for (final r in rows) {
      final v = valueOf(r['number'] as String, prefix);
      values[r['id'] as int] = v;
      final k = (r['p'] as int, v ?? r['number'] as String);
      if (r['live'] == 1) liveCount[k] = (liveCount[k] ?? 0) + 1;
    }
    for (final r in rows) {
      final v = values[r['id'] as int];
      if (v == null || v == r['number']) continue;
      final k = (r['p'] as int, v);
      final live = r['live'] == 1;
      if (live ? (liveCount[k] ?? 0) > 1 : liveCount.containsKey(k)) {
        if (live) {
          clashes.add({
            'kind': kind,
            'id': r['id'],
            'number': r['number'],
            'value': v,
          });
        }
        continue;
      }
      db.execute('UPDATE $table SET number = ?, sort_key = ? WHERE id = ?;', [
        v,
        sortKey(v),
        r['id'],
      ]);
    }
  }

  convert('cuts', 'episode_id', prefixOf('cut_style', 'C'), 'cut');
  convert('episodes', 'work_id', prefixOf('episode_style', '#'), 'episode');
  if (clashes.isNotEmpty) {
    db.execute(
      'INSERT OR REPLACE INTO settings (key, value) '
      "VALUES ('number_clashes', ?);",
      [jsonEncode(clashes)],
    );
  }
}

/// 유저 2026-11-28 (정정): an event belongs to one card — a part × stage,
/// or the part-less cuts of an episode × stage — not to the whole episode.
/// `stage_id` set = a card event (with `part_id`, NULL for the part-less
/// card); NULL = an episode event as before (or global, no episode).
/// Existing rows stay as they are.
void _v19CardEvents(CommonDatabase db) {
  for (final sql in const [
    'ALTER TABLE events ADD COLUMN part_id INTEGER '
        'REFERENCES parts(id) ON DELETE CASCADE;',
    'ALTER TABLE events ADD COLUMN stage_id INTEGER '
        'REFERENCES work_stages(id) ON DELETE CASCADE;',
    'CREATE INDEX events_card ON events(stage_id, part_id) '
        'WHERE stage_id IS NOT NULL;',
  ]) {
    db.execute(sql);
  }
}

/// 유저 2026-11-28: a day off is an event of its own (no episode) marked
/// `rest`. Every day of every days_off range becomes one such event (its
/// note as the title, else empty — the view names it), and days_off goes.
void _v18DaysOffAreEvents(CommonDatabase db) {
  db.execute('ALTER TABLE events ADD COLUMN rest INTEGER NOT NULL DEFAULT 0;');
  for (final r in db.select(
    'SELECT start_date, end_date, note FROM days_off ORDER BY start_date, id;',
  )) {
    final start = DateTime.parse(r['start_date'] as String);
    final end = DateTime.parse(r['end_date'] as String);
    for (
      var d = DateTime.utc(start.year, start.month, start.day);
      !d.isAfter(DateTime.utc(end.year, end.month, end.day));
      d = d.add(const Duration(days: 1))
    ) {
      db.execute(
        'INSERT INTO events (episode_id, day, time_min, title, note, rest) '
        'VALUES (NULL, ?, NULL, ?, NULL, 1);',
        [d.toIso8601String().substring(0, 10), r['note'] ?? ''],
      );
    }
  }
  db.execute('DROP TABLE days_off;');
}

/// 유저 2026-11-28: a colour per client (ARGB, null = default grey) and
/// events on the calendar that are not work (아후레코 …): a local day as
/// `YYYY-MM-DD`, an optional time in minutes, a title and a note, tied to
/// an episode or (episode_id NULL) to none.
void _v17ColorsAndEvents(CommonDatabase db) {
  for (final sql in const [
    'ALTER TABLE clients ADD COLUMN color INTEGER;',
    '''
CREATE TABLE events (
  id INTEGER PRIMARY KEY,
  episode_id INTEGER REFERENCES episodes(id) ON DELETE CASCADE,
  day TEXT NOT NULL,
  time_min INTEGER CHECK (time_min IS NULL OR time_min BETWEEN 0 AND 1439),
  title TEXT NOT NULL,
  note TEXT
);''',
    'CREATE INDEX events_day ON events(day);',
  ]) {
    db.execute(sql);
  }
}

/// 유저 2026-11-28: 「표기 = 표시만」. Cut and episode numbers are stored as
/// values — `C012A` → `12A`, `#07` → `7` — and shown in the document's
/// styles; names that are not numbers (`BANK1`, `SP`) stay as typed. The
/// prefix read off is the style's (any case) or none. Where two live
/// names become one value (`C1` and `C001` in one episode) both stay as
/// typed. And 감독 · 총감독 also check LO and 원화 (Anicel's checkers per
/// work allow it).
void _v16NumbersAsValues(CommonDatabase db) {
  String prefixOf(String key, String fallback) {
    final rows = db.select('SELECT value FROM settings WHERE key = ?;', [key]);
    if (rows.isEmpty) return fallback;
    final m = jsonDecode(rows.first['value'] as String);
    return m is Map && m['prefix'] is String ? m['prefix'] as String : fallback;
  }

  // A literal copy of the rule, so this step never changes once shipped.
  final typedValue = RegExp(r'^0*(\d{1,9})([A-Za-z]*)$');
  String? valueOf(String typed, String prefix) {
    final t = typed.trim();
    final body =
        prefix.isNotEmpty &&
            t.length > prefix.length &&
            t.substring(0, prefix.length).toLowerCase() == prefix.toLowerCase()
        ? t.substring(prefix.length)
        : t;
    final m = typedValue.firstMatch(body);
    return m == null ? null : '${int.parse(m[1]!)}${m[2]!.toUpperCase()}';
  }

  String sortKey(String label) => label.trim().toLowerCase().replaceAllMapped(
    RegExp(r'\d+'),
    (m) => m[0]!.replaceFirst(RegExp('^0+(?=.)'), '').padLeft(10, '0'),
  );

  void convert(String table, String parent, String prefix) {
    final rows = db.select(
      'SELECT id, $parent AS p, number, archived_at IS NULL AS live '
      'FROM $table;',
    );
    // Values two live rows of one parent would share stay as typed.
    final liveCount = <(int, String), int>{};
    final values = <int, String?>{};
    for (final r in rows) {
      final v = valueOf(r['number'] as String, prefix);
      values[r['id'] as int] = v;
      if (v != null && r['live'] == 1) {
        final k = (r['p'] as int, v);
        liveCount[k] = (liveCount[k] ?? 0) + 1;
      }
    }
    for (final r in rows) {
      final v = values[r['id'] as int];
      if (v == null || v == r['number']) continue;
      if ((liveCount[(r['p'] as int, v)] ?? 0) > 1) continue;
      if (r['live'] != 1 && liveCount.containsKey((r['p'] as int, v))) {
        continue; // an archived twin of a live value keeps its name
      }
      db.execute('UPDATE $table SET number = ?, sort_key = ? WHERE id = ?;', [
        v,
        sortKey(v),
        r['id'],
      ]);
    }
  }

  convert('cuts', 'episode_id', prefixOf('cut_style', 'C'));
  convert('episodes', 'work_id', prefixOf('episode_style', '#'));

  for (final (role, stages) in const [
    ('감독', ['LO/감독', '원화/감독']),
    ('총감독', ['LO/총감독', '원화/총감독']),
  ]) {
    for (final r in db.select('SELECT id FROM roles WHERE name = ?;', [role])) {
      final id = r['id'] as int;
      var pos =
          db.select(
                'SELECT COALESCE(MAX(position) + 1, 0) AS p '
                'FROM role_stages WHERE role_id = ?;',
                [id],
              ).first['p']
              as int;
      for (final s in stages) {
        db.execute(
          'INSERT INTO role_stages (role_id, stage_name, position) '
          'SELECT ?, ?, ? WHERE NOT EXISTS (SELECT 1 FROM role_stages '
          'WHERE role_id = ? AND stage_name = ?);',
          [id, s, pos++, id, s],
        );
      }
    }
  }
}

/// A task taken off the user's hands (someone else does it now, 유저
/// 2026-11-28): out of the lists and the pace, still in the time
/// statistics. Not a delete.
void _v13HandedOff(CommonDatabase db) {
  db
    ..execute('ALTER TABLE tasks ADD COLUMN handed_off_at INTEGER;')
    ..execute('ALTER TABLE tasks ADD COLUMN handed_off_note TEXT;');
}

/// Deadlines in revisions (1st, 2nd … — a deadline extended after talking
/// it over) and the "waiting" flag (유저 2026-11-28).
///
/// `due_revisions` keeps every revision of a part × stage deadline or of a
/// task's own; the existing `part_stage_dues.due_at` / `tasks.due_at`
/// stay as the CURRENT (last) revision, kept in step by the store, so every
/// reader keeps working. Existing deadlines become revision 1.
///
/// Waiting: a part × stage row in `part_stage_waits` puts its cuts on hold;
/// a task's `wait_state` overrides it (1 waiting, 0 not, NULL follow).
void _v12DueRevisionsAndWaits(CommonDatabase db) {
  final now = DateTime.now().toUtc().millisecondsSinceEpoch;
  for (final sql in [
    '''
CREATE TABLE due_revisions (
  id INTEGER PRIMARY KEY,
  part_id INTEGER REFERENCES parts(id),
  stage_id INTEGER REFERENCES work_stages(id),
  task_id INTEGER REFERENCES tasks(id),
  revision INTEGER NOT NULL CHECK (revision >= 1),
  due_at INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  CHECK ((task_id IS NULL AND part_id IS NOT NULL AND stage_id IS NOT NULL)
      OR (task_id IS NOT NULL AND part_id IS NULL AND stage_id IS NULL))
);''',
    'CREATE UNIQUE INDEX due_revisions_part ON due_revisions'
        '(part_id, stage_id, revision) WHERE task_id IS NULL;',
    'CREATE UNIQUE INDEX due_revisions_task ON due_revisions'
        '(task_id, revision) WHERE task_id IS NOT NULL;',
    'INSERT INTO due_revisions (part_id, stage_id, revision, due_at, '
        'created_at) SELECT part_id, stage_id, 1, due_at, $now '
        'FROM part_stage_dues;',
    'INSERT INTO due_revisions (task_id, revision, due_at, created_at) '
        'SELECT id, 1, due_at, COALESCE(received_at, $now) FROM tasks '
        'WHERE due_at IS NOT NULL;',
    '''
CREATE TABLE part_stage_waits (
  part_id INTEGER NOT NULL REFERENCES parts(id),
  stage_id INTEGER NOT NULL REFERENCES work_stages(id),
  reason TEXT,
  until_at INTEGER,
  since_at INTEGER NOT NULL,
  PRIMARY KEY (part_id, stage_id)
);''',
    'ALTER TABLE tasks ADD COLUMN wait_state INTEGER '
        'CHECK (wait_state IN (0, 1));',
    'ALTER TABLE tasks ADD COLUMN wait_reason TEXT;',
    'ALTER TABLE tasks ADD COLUMN wait_until INTEGER;',
    'ALTER TABLE tasks ADD COLUMN wait_since INTEGER;',
  ]) {
    db.execute(sql);
  }
}

/// The deadline in force when a task was first handed in, so deadline
/// adherence does not move when a deadline is edited later. Existing
/// hand-ins take today's deadline — the best record there is.
void _v11SubmittedDue(CommonDatabase db) {
  db
    ..execute('ALTER TABLE tasks ADD COLUMN submitted_due_at INTEGER;')
    ..execute('''
UPDATE tasks SET submitted_due_at =
  (SELECT due_at FROM task_dues WHERE task_id = tasks.id)
WHERE submitted_at IS NOT NULL;''');
}

/// Conventions: instants are UTC epoch milliseconds; money is an integer
/// in the currency's smallest unit; rows are soft-deleted via
/// `archived_at` because finished work must stay countable.
void _v2Catalogue(CommonDatabase db) {
  for (final sql in const [
    // closing_day NULL means the last day of the month.
    '''
CREATE TABLE clients (
  id INTEGER PRIMARY KEY,
  name TEXT NOT NULL,
  closing_day INTEGER CHECK (closing_day BETWEEN 1 AND 31),
  archived_at INTEGER
);''',
    '''
CREATE TABLE works (
  id INTEGER PRIMARY KEY,
  client_id INTEGER REFERENCES clients(id),
  title TEXT NOT NULL,
  currency TEXT NOT NULL DEFAULT 'JPY' CHECK (length(currency) = 3),
  created_at INTEGER NOT NULL,
  archived_at INTEGER
);''',
    // A work's own ordered, editable list of process stages.
    '''
CREATE TABLE work_stages (
  id INTEGER PRIMARY KEY,
  work_id INTEGER NOT NULL REFERENCES works(id),
  name TEXT NOT NULL,
  position INTEGER NOT NULL,
  archived_at INTEGER
);''',
    'CREATE INDEX work_stages_work ON work_stages(work_id, position);',
    '''
CREATE TABLE episodes (
  id INTEGER PRIMARY KEY,
  work_id INTEGER NOT NULL REFERENCES works(id),
  number TEXT NOT NULL,
  sort_key TEXT NOT NULL,
  title TEXT,
  archived_at INTEGER
);''',
    'CREATE INDEX episodes_work ON episodes(work_id, sort_key);',
    // length_ms: cut length, for per-second rates.
    '''
CREATE TABLE cuts (
  id INTEGER PRIMARY KEY,
  episode_id INTEGER NOT NULL REFERENCES episodes(id),
  number TEXT NOT NULL,
  sort_key TEXT NOT NULL,
  length_ms INTEGER CHECK (length_ms IS NULL OR length_ms >= 0),
  note TEXT,
  archived_at INTEGER
);''',
    'CREATE INDEX cuts_episode ON cuts(episode_id, sort_key);',
    '''
CREATE UNIQUE INDEX cuts_live_number ON cuts(episode_id, number)
  WHERE archived_at IS NULL;''',
    // The storyboard is one unit of work for an episode, not a cut.
    '''
CREATE TABLE storyboards (
  id INTEGER PRIMARY KEY,
  episode_id INTEGER NOT NULL REFERENCES episodes(id),
  label TEXT NOT NULL,
  archived_at INTEGER
);''',
    'CREATE INDEX storyboards_episode ON storyboards(episode_id);',
    // Default rate for a stage within an episode.
    '''
CREATE TABLE episode_rates (
  episode_id INTEGER NOT NULL REFERENCES episodes(id),
  stage_id INTEGER NOT NULL REFERENCES work_stages(id),
  unit TEXT NOT NULL CHECK (unit IN ('fixed', 'per_second')),
  amount INTEGER NOT NULL CHECK (amount >= 0),
  PRIMARY KEY (episode_id, stage_id)
);''',
    // One task = one stage of one cut or storyboard that is the user's.
    // rate_* override the episode rate when set.
    '''
CREATE TABLE tasks (
  id INTEGER PRIMARY KEY,
  stage_id INTEGER NOT NULL REFERENCES work_stages(id),
  cut_id INTEGER REFERENCES cuts(id),
  storyboard_id INTEGER REFERENCES storyboards(id),
  status TEXT NOT NULL DEFAULT 'received' CHECK (status IN
    ('received', 'in_progress', 'submitted', 'retake', 'done')),
  received_at INTEGER,
  due_at INTEGER,
  submitted_at INTEGER,
  done_at INTEGER,
  rate_unit TEXT CHECK (rate_unit IN ('fixed', 'per_second')),
  rate_amount INTEGER CHECK (rate_amount >= 0),
  note TEXT,
  archived_at INTEGER,
  CHECK ((cut_id IS NULL) <> (storyboard_id IS NULL)),
  CHECK ((rate_unit IS NULL) = (rate_amount IS NULL))
);''',
    '''
CREATE UNIQUE INDEX tasks_live_cut ON tasks(stage_id, cut_id)
  WHERE cut_id IS NOT NULL AND archived_at IS NULL;''',
    '''
CREATE UNIQUE INDEX tasks_live_storyboard ON tasks(stage_id, storyboard_id)
  WHERE storyboard_id IS NOT NULL AND archived_at IS NULL;''',
    'CREATE INDEX tasks_due ON tasks(due_at) WHERE archived_at IS NULL;',
    'CREATE INDEX tasks_cut ON tasks(cut_id);',
    // take 2, 3, … without limit. Free unless marked paid.
    '''
CREATE TABLE retakes (
  id INTEGER PRIMARY KEY,
  task_id INTEGER NOT NULL REFERENCES tasks(id),
  take INTEGER NOT NULL CHECK (take >= 2),
  received_at INTEGER,
  due_at INTEGER,
  submitted_at INTEGER,
  paid INTEGER NOT NULL DEFAULT 0 CHECK (paid IN (0, 1)),
  amount INTEGER CHECK (amount >= 0),
  note TEXT,
  UNIQUE (task_id, take),
  CHECK (paid = 1 OR amount IS NULL)
);''',
  ]) {
    db.execute(sql);
  }
}

/// The schema version this build expects.
int get latestSchemaVersion => migrations.isEmpty ? 0 : migrations.last.version;

/// Thrown when the file was written by a newer build than this one.
class SchemaTooNewException implements Exception {
  SchemaTooNewException(this.found, this.supported);

  final int found;
  final int supported;

  @override
  String toString() =>
      'CommonDatabase schema v$found is newer than this build supports (v$supported).';
}

/// Brings [db] up to the latest version. Each step runs in its own
/// transaction together with its `user_version` bump, so a crash mid-way
/// leaves the file at the last completed version, never half-migrated.
void migrate(CommonDatabase db, {List<Migration>? steps}) {
  final all = steps ?? migrations;
  final target = all.isEmpty ? 0 : all.last.version;
  final current = db.userVersion;
  if (current > target) throw SchemaTooNewException(current, target);
  for (var i = 0; i < all.length; i++) {
    final step = all[i];
    if (step.version != i + 1) {
      throw StateError('Migration versions must be contiguous from 1.');
    }
    if (step.version <= current) continue;
    // Foreign keys can only be switched outside a transaction.
    final keysWereOn = db.select('PRAGMA foreign_keys;').first.columnAt(0) == 1;
    if (step.rebuildsTables) db.execute('PRAGMA foreign_keys = OFF;');
    try {
      db.execute('BEGIN IMMEDIATE;');
      try {
        step.apply(db);
        if (step.rebuildsTables) {
          final broken = db.select('PRAGMA foreign_key_check;');
          if (broken.isNotEmpty) {
            throw StateError(
              'Migration ${step.version} left ${broken.length} rows '
              'referring to nothing (first: ${broken.first}).',
            );
          }
        }
        db.userVersion = step.version;
        db.execute('COMMIT;');
      } catch (_) {
        db.execute('ROLLBACK;');
        rethrow;
      }
    } finally {
      if (step.rebuildsTables && keysWereOn) {
        db.execute('PRAGMA foreign_keys = ON;');
      }
    }
  }
}

/// Rebuilds [table] as [create] (a `CREATE TABLE` naming it [table]),
/// copying [columns] across, with its indexes as they were — inside a
/// [Migration.rebuildsTables] step. The views are dropped and made again
/// around it by the step ([_withViewsAside]), as SQLite asks.
void _rebuild(
  CommonDatabase db,
  String table,
  String create,
  List<String> columns,
) {
  final indexes = [
    for (final r in db.select(
      "SELECT sql FROM sqlite_master WHERE type = 'index' "
      'AND tbl_name = ? AND sql IS NOT NULL;',
      [table],
    ))
      r['sql'] as String,
  ];
  final temp = '${table}_rebuilt';
  final list = columns.join(', ');
  db
    ..execute(
      create.replaceFirst('CREATE TABLE $table ', 'CREATE TABLE $temp '),
    )
    ..execute('INSERT INTO $temp ($list) SELECT $list FROM $table;')
    ..execute('DROP TABLE $table;')
    ..execute('ALTER TABLE $temp RENAME TO $table;');
  for (final sql in indexes) {
    db.execute(sql);
  }
}

/// Runs [body] with every view dropped, then makes them again as they were
/// — renaming or dropping a table a view reads is refused otherwise.
void _withViewsAside(CommonDatabase db, void Function() body) {
  final views = [
    for (final r in db.select(
      "SELECT name, sql FROM sqlite_master WHERE type = 'view' ORDER BY rowid;",
    ))
      (name: r['name'] as String, sql: r['sql'] as String),
  ];
  for (final v in views.reversed) {
    db.execute('DROP VIEW "${v.name}";');
  }
  body();
  for (final v in views) {
    db.execute(v.sql);
  }
}

void _v3PartsAndSettings(CommonDatabase db) {
  for (final sql in const [
    // A part is the bundle of cuts the user is assigned within an episode
    // ("part B, 11 cuts"). planned_cut_count may be known before the cut
    // list arrives.
    '''
CREATE TABLE parts (
  id INTEGER PRIMARY KEY,
  episode_id INTEGER NOT NULL REFERENCES episodes(id),
  label TEXT NOT NULL,
  sort_key TEXT NOT NULL,
  planned_cut_count INTEGER
    CHECK (planned_cut_count IS NULL OR planned_cut_count >= 0),
  note TEXT,
  archived_at INTEGER
);''',
    'CREATE INDEX parts_episode ON parts(episode_id, sort_key);',
    'ALTER TABLE cuts ADD COLUMN part_id INTEGER REFERENCES parts(id);',
    'CREATE INDEX cuts_part ON cuts(part_id);',
    // The part's deadline for a stage; a cut task follows it unless the
    // task sets its own due_at.
    '''
CREATE TABLE part_stage_dues (
  part_id INTEGER NOT NULL REFERENCES parts(id),
  stage_id INTEGER NOT NULL REFERENCES work_stages(id),
  due_at INTEGER NOT NULL,
  PRIMARY KEY (part_id, stage_id)
);''',
    '''
CREATE VIEW task_dues AS
SELECT t.id AS task_id,
       COALESCE(t.due_at, d.due_at) AS due_at,
       t.due_at IS NULL AND d.due_at IS NOT NULL AS from_part
FROM tasks t
LEFT JOIN cuts c ON c.id = t.cut_id
LEFT JOIN part_stage_dues d
  ON d.part_id = c.part_id AND d.stage_id = t.stage_id;''',
    'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);',
    'ALTER TABLE work_intervals ADD COLUMN task_id INTEGER REFERENCES tasks(id);',
    'CREATE INDEX work_intervals_task ON work_intervals(task_id);',
  ]) {
    db.execute(sql);
  }
}

void _v4StagePresets(CommonDatabase db) {
  for (final sql in const [
    // A named, editable list of stages. A new work copies one; editing a
    // preset never changes existing works. Exactly one is the default.
    '''
CREATE TABLE stage_presets (
  id INTEGER PRIMARY KEY,
  name TEXT NOT NULL,
  is_default INTEGER NOT NULL DEFAULT 0 CHECK (is_default IN (0, 1))
);''',
    '''
CREATE UNIQUE INDEX stage_presets_one_default ON stage_presets(is_default)
  WHERE is_default = 1;''',
    '''
CREATE TABLE stage_preset_items (
  id INTEGER PRIMARY KEY,
  preset_id INTEGER NOT NULL REFERENCES stage_presets(id),
  name TEXT NOT NULL,
  position INTEGER NOT NULL
);''',
    '''
CREATE INDEX stage_preset_items_preset
  ON stage_preset_items(preset_id, position);''',
    "INSERT INTO stage_presets (id, name, is_default) VALUES (1, '기본', 1);",
  ]) {
    db.execute(sql);
  }
  // Seeded with a literal copy so this step never changes once shipped,
  // whatever later happens to the factory list in the models.
  const seed = [
    '콘티',
    '콘티 체크',
    'LO',
    'LO 연출 수정',
    'LO 작감 수정',
    'LO 총작감 수정',
    '원화',
    '원화 연출 수정',
    '원화 작감 수정',
    '원화 총작감 수정',
  ];
  for (var i = 0; i < seed.length; i++) {
    db.execute(
      'INSERT INTO stage_preset_items (preset_id, name, position) '
      'VALUES (1, ?, ?);',
      [seed[i], i],
    );
  }
}

void _v5WorkRounding(CommonDatabase db) {
  // NULL follows the app-wide setting.
  db.execute('''
ALTER TABLE works ADD COLUMN seconds_rounding TEXT
  CHECK (seconds_rounding IN ('exact', 'up', 'down', 'nearest'));''');
}

void _v6PlansAndDefaultUnit(CommonDatabase db) {
  for (final sql in const [
    // Preselected when entering an episode's rates; rates keep their own.
    '''
ALTER TABLE works ADD COLUMN default_rate_unit TEXT NOT NULL DEFAULT 'fixed'
  CHECK (default_rate_unit IN ('fixed', 'per_second'));''',
    // The user's own plan for a part × stage, beside the production
    // deadline in part_stage_dues. Either end may be open.
    '''
CREATE TABLE part_stage_plans (
  part_id INTEGER NOT NULL REFERENCES parts(id),
  stage_id INTEGER NOT NULL REFERENCES work_stages(id),
  start_at INTEGER,
  end_at INTEGER,
  PRIMARY KEY (part_id, stage_id),
  CHECK (start_at IS NOT NULL OR end_at IS NOT NULL),
  CHECK (start_at IS NULL OR end_at IS NULL OR end_at >= start_at)
);''',
    // A cut's own plan, overriding its part's field by field.
    'ALTER TABLE tasks ADD COLUMN plan_start_at INTEGER;',
    'ALTER TABLE tasks ADD COLUMN plan_end_at INTEGER;',
  ]) {
    db.execute(sql);
  }
}

void _v7DaysOff(CommonDatabase db) {
  // Calendar days the user does not work (a trip, a holiday), as local
  // ISO dates — whole days, not instants, so they never shift with the
  // time zone. A single day has start = end.
  db.execute('''
CREATE TABLE days_off (
  id INTEGER PRIMARY KEY,
  start_date TEXT NOT NULL CHECK (start_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  end_date TEXT NOT NULL CHECK (end_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
  note TEXT,
  CHECK (end_date >= start_date)
);''');
  db.execute('CREATE INDEX days_off_end ON days_off(end_date);');
}

void _v8LiveTasks(CommonDatabase db) {
  // A task is live only when it and everything above it is: archiving a
  // work, episode, part, cut or storyboard hides what lies beneath without
  // touching it, so restoring brings it all back. Hidden stages do not
  // hide their tasks.
  db.execute('''
CREATE VIEW live_tasks AS
SELECT t.* FROM tasks t
JOIN work_stages s ON s.id = t.stage_id
JOIN works w ON w.id = s.work_id
LEFT JOIN cuts c ON c.id = t.cut_id
LEFT JOIN storyboards sb ON sb.id = t.storyboard_id
JOIN episodes e ON e.id = COALESCE(c.episode_id, sb.episode_id)
LEFT JOIN parts p ON p.id = c.part_id
WHERE t.archived_at IS NULL AND w.archived_at IS NULL
  AND e.archived_at IS NULL
  AND (c.id IS NULL OR c.archived_at IS NULL)
  AND (sb.id IS NULL OR sb.archived_at IS NULL)
  AND (p.id IS NULL OR p.archived_at IS NULL);''');
}

void _v9KickoffAndOrder(CommonDatabase db) {
  for (final sql in const [
    // When production work really began for a part × stage (a drawing
    // meeting, say): with the deadline, the production schedule. A cut
    // task may carry its own.
    '''
CREATE TABLE part_stage_kickoffs (
  part_id INTEGER NOT NULL REFERENCES parts(id),
  stage_id INTEGER NOT NULL REFERENCES work_stages(id),
  kickoff_at INTEGER NOT NULL,
  PRIMARY KEY (part_id, stage_id)
);''',
    'ALTER TABLE tasks ADD COLUMN kickoff_at INTEGER;',
    // The user's drag order of schedule units, by group key
    // (part:<part>:<stage>, nopart:<episode>:<stage>, storyboard:<task>).
    '''
CREATE TABLE group_order (
  group_key TEXT PRIMARY KEY,
  position INTEGER NOT NULL
);''',
  ]) {
    db.execute(sql);
  }
}

void _v10RolesPinsSharedCuts(CommonDatabase db) {
  for (final sql in const [
    // A role (원화, 작감 …) names the stages the user takes on; choosing it
    // when registering work creates a task for each of them.
    '''
CREATE TABLE roles (
  id INTEGER PRIMARY KEY,
  name TEXT NOT NULL,
  position INTEGER NOT NULL
);''',
    '''
CREATE TABLE role_stages (
  role_id INTEGER NOT NULL REFERENCES roles(id),
  stage_name TEXT NOT NULL,
  position INTEGER NOT NULL,
  PRIMARY KEY (role_id, stage_name)
);''',
    // A calendar bar the user dragged to a lane, by group key.
    '''
CREATE TABLE lane_pins (
  group_key TEXT PRIMARY KEY,
  lane INTEGER NOT NULL CHECK (lane >= 0)
);''',
    // Cuts drawn as one shared cut (겸용) keep their own rows, lengths and
    // tasks; they only point at the group's first cut.
    'ALTER TABLE cuts ADD COLUMN shared_with INTEGER REFERENCES cuts(id);',
    'CREATE INDEX cuts_shared ON cuts(shared_with);',
    // How a work writes cut numbers: prefix and zero-padded digits
    // (C + 3 → C001). The user types only the number.
    "ALTER TABLE works ADD COLUMN cut_prefix TEXT NOT NULL DEFAULT 'C';",
    '''
ALTER TABLE works ADD COLUMN cut_digits INTEGER NOT NULL DEFAULT 3
  CHECK (cut_digits BETWEEN 1 AND 8);''',
  ]) {
    db.execute(sql);
  }
  // Seeded with a literal copy so this step never changes once shipped.
  const roles = [
    // Ranks only (user): 원화 · 연출 · 작감 · 총작감 · 콘티.
    ('원화', ['LO', '원화']),
    ('연출', ['LO 연출 수정', '원화 연출 수정']),
    ('작감', ['LO 작감 수정', '원화 작감 수정']),
    ('총작감', ['LO 총작감 수정', '원화 총작감 수정']),
    ('콘티', ['콘티']),
  ];
  for (var i = 0; i < roles.length; i++) {
    db.execute('INSERT INTO roles (name, position) VALUES (?, ?);', [
      roles[i].$1,
      i,
    ]);
    final id = db.lastInsertRowId;
    final stages = roles[i].$2;
    for (var j = 0; j < stages.length; j++) {
      db.execute(
        'INSERT INTO role_stages (role_id, stage_name, position) '
        'VALUES (?, ?, ?);',
        [id, stages[j], j],
      );
    }
  }
}
