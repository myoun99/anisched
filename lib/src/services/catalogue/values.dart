/// How the document stores values, both ways: instants, days, optional
/// text, and id lists bound to a query.
library;

/// An instant as stored: milliseconds since the epoch.
int msOf(DateTime t) => t.toUtc().millisecondsSinceEpoch;

/// [msOf] for a value that may be missing.
int? msOrNull(DateTime? t) => t == null ? null : msOf(t);

/// A stored instant, in UTC.
DateTime utcOf(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

/// [utcOf] for a column that may be NULL.
DateTime? utcOrNull(Object? ms) => ms == null ? null : utcOf(ms as int);

/// The local day of [d] as stored (`2026-11-28`).
String dayText(DateTime d) => isoDate(d.isUtc ? d.toLocal() : d);

/// [d]'s own year, month and day as stored, whatever its zone.
String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// A stored day, as a local date.
DateTime dayOfText(String day) => DateTime.parse(day);

/// Optional text the user typed: trimmed, null when blank.
String? textOrNull(String? s) =>
    s == null || s.trim().isEmpty ? null : s.trim();

/// SQL for "in the JSON id list bound here" ([jsonIds]).
const inJsonIds = 'IN (SELECT value FROM json_each(?))';

/// Ids as the JSON list [inJsonIds] reads — any number of them, where a
/// `?` each would run into SQLite's limit.
String jsonIds(Iterable<int> ids) => '[${ids.join(',')}]';
