/// What counts as one cut, in SQL — for the counts the database makes
/// (paces) and the head cut the rows carry.
library;

/// A shared group's head cut (the first) for cut row [c], or NULL when
/// the cut is in no group with a live other cut.
String sharedHeadSql(String c) =>
    '''
CASE WHEN $c.shared_with IS NOT NULL OR EXISTS (
SELECT 1 FROM cuts m WHERE m.shared_with = $c.id AND m.archived_at IS NULL)
THEN COALESCE($c.shared_with, $c.id) END''';

/// `TaskRow.unitKey` in SQL, for task row [t] and its cut row [c]: what
/// counts as one cut.
String unitKeySql(String t, String c) =>
    "COALESCE('h' || $t.stage_id || ':' || ${sharedHeadSql(c)}, "
    "'t' || $t.id)";
