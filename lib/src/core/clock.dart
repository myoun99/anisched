/// Source of the current instant. Injected so time-dependent code can be
/// tested with a fixed clock instead of the wall clock.
///
/// It answers in the user's own time zone: `now.day` is the day on their
/// wall. (It answered in UTC until 2026-12-24: early in the morning in
/// Japan "today" was yesterday, in the evening in America tomorrow.)
/// What is stored is an instant either way.
typedef Clock = DateTime Function();

/// The wall clock.
DateTime systemClock() => DateTime.now();
