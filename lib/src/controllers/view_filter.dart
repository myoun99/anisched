import '../models/progress.dart';

/// The deadline windows the filter offers. Except [all], handed-in work
/// (submitted or done) never matches.
enum DueRange { all, today, late, within3, within14, later }

/// What the list and the timeline show: one deadline window, one client,
/// one work, and whether done work is listed.
class ViewFilter {
  const ViewFilter({
    this.range = DueRange.all,
    this.clientId,
    this.workId,
    this.showDone = false,
    this.showHandedOff = false,
    this.showArchived = false,
  });

  final DueRange range;
  final int? clientId;
  final int? workId;
  final bool showDone;

  /// Also list work pulled from the user (引き上げ).
  final bool showHandedOff;

  /// Also list work put away (보관), faded.
  final bool showArchived;

  bool get isDefault =>
      range == DueRange.all &&
      clientId == null &&
      workId == null &&
      !showDone &&
      !showHandedOff &&
      !showArchived;

  ViewFilter copyWith({
    DueRange? range,
    int? Function()? clientId,
    int? Function()? workId,
    bool? showDone,
    bool? showHandedOff,
    bool? showArchived,
  }) => ViewFilter(
    range: range ?? this.range,
    clientId: clientId == null ? this.clientId : clientId(),
    workId: workId == null ? this.workId : workId(),
    showDone: showDone ?? this.showDone,
    showHandedOff: showHandedOff ?? this.showHandedOff,
    showArchived: showArchived ?? this.showArchived,
  );

  /// Whether [g] passes, as of [now]. [clientOf] maps work ids to their
  /// client ids.
  bool matches(
    PartGroup g,
    DateTime now,
    Map<int, int?> clientOf, {
    int dayStartMinutes = 0,
  }) {
    // Handed in (submitted) work leaves the list unless asked for.
    // Put away work, when shown, shows whatever its state.
    if (!showDone && g.status.isHanded && !g.archived) return false;
    if (workId != null && g.workId != workId) return false;
    if (clientId != null && clientOf[g.workId] != clientId) return false;
    if (range == DueRange.all) return true;
    if (!g.status.isOpen) return false; // handed in: submitted or done
    if (range == DueRange.today) {
      final start = g.planStartAt ?? g.kickoffAt;
      return start != null && !start.isAfter(now);
    }
    final due = g.dueAt;
    if (due == null) return false;
    final d = dueInDays(due, now, dayStartMinutes);
    return switch (range) {
      DueRange.late => d < 0,
      DueRange.within3 => d >= 0 && d <= 3,
      DueRange.within14 => d > 3 && d <= 14,
      DueRange.later => d > 14,
      DueRange.all || DueRange.today => true,
    };
  }
}
