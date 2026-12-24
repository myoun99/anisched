import 'package:flutter/material.dart';

import '../controllers/unit_actions.dart';
import 'instant.dart';

/// The app's clock for the widgets under it (the shell's: a test's fixed
/// day, else the wall clock): the date picker's 「today」 among them, so
/// it never reads the machine's own day behind the app's back.
class ClockScope extends InheritedWidget {
  const ClockScope({super.key, required this.clock, required super.child});

  final DateTime Function() clock;

  /// Now by the nearest scope, or the wall clock without one.
  static DateTime nowOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ClockScope>()?.clock() ??
      DateTime.now();

  @override
  bool updateShouldNotify(ClockScope old) => old.clock != clock;
}

/// Makes a deadline tappable: a tap opens the date picker (at once, no
/// transition) and hands back the picked day, at the end of that day.
/// The one widget for every place a deadline shows (list, details, cut
/// chips, timeline); without [onPicked] it shows [child] as is.
/// The one date picker: it opens on [value]'s month with that day marked;
/// without one on [near] (the paired date: a deadline's start, a start's
/// deadline); without either on [today] (now). No day past [last] can be
/// picked (a start past its deadline).
Future<DateTime?> pickDay(
  BuildContext context, {
  required String title,
  DateTime? value,
  DateTime? near,
  DateTime? today,
  DateTime? last,
}) {
  final now = (today ?? ClockScope.nowOf(context)).toLocal();
  final at = (value ?? near ?? now).toLocal();
  final end = last?.toLocal();
  final from = end != null && at.isAfter(end) ? end : at;
  final open = DateTime(from.year, from.month, from.day);
  final low = open.isBefore(now) ? open : now;
  final high = open.isAfter(now) ? open : now;
  return showInstantDatePicker(
    context: context,
    firstDate: DateTime(low.year - 2),
    lastDate: end == null
        ? DateTime(high.year + 3, 12, 31)
        : DateTime(end.year, end.month, end.day),
    initialDate: open,
    title: title,
  );
}

/// The one time-of-day picker, open on [initial].
Future<TimeOfDay?> pickTime(
  BuildContext context, {
  required String title,
  required TimeOfDay initial,
}) => showTimePicker(context: context, initialTime: initial, helpText: title);

class DueButton extends StatelessWidget {
  const DueButton({
    super.key,
    required this.due,
    required this.onPicked,
    required this.child,
    required this.title,
    this.near,
    this.last,
  });

  /// The latest day that can be picked ([pickDay]).
  final DateTime? last;

  /// The date paired with this one (a deadline's start, a start's
  /// deadline): where the picker opens while [due] is empty.
  final DateTime? near;

  /// What is being picked, as the picker's heading (「마감 날짜」 …).
  final String title;

  final DateTime? due;
  final ValueChanged<DateTime>? onPicked;
  final Widget child;

  Future<void> pick(BuildContext context) async {
    final cb = onPicked;
    if (cb == null) return;
    final d = await pickDay(
      context,
      title: title,
      value: due,
      near: near,
      last: last,
    );
    if (d != null) cb(endOfDay(d));
  }

  @override
  Widget build(BuildContext context) {
    if (onPicked == null) return child;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => pick(context),
      child: child,
    );
  }
}
