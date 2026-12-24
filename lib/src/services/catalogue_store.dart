import 'catalogue/catalogue_reads.dart';
import 'catalogue/writes/archive_writes.dart';
import 'catalogue/writes/cut_writes.dart';
import 'catalogue/writes/delete_writes.dart';
import 'catalogue/writes/event_writes.dart';
import 'catalogue/writes/lane_writes.dart';
import 'catalogue/writes/place_writes.dart';
import 'catalogue/writes/plan_writes.dart';
import 'catalogue/writes/preset_writes.dart';
import 'catalogue/writes/schedule_writes.dart';
import 'catalogue/writes/stage_writes.dart';
import 'catalogue/writes/status_writes.dart';
import 'catalogue/writes/task_writes.dart';
import 'catalogue/writes/transactions.dart';
import 'catalogue/writes/waiting_writes.dart';
import 'catalogue/writes/work_writes.dart';

/// The work catalogue: every read ([CatalogueReads]) and every write that
/// carries a rule beyond a plain INSERT — default stages, natural sort
/// keys, retake numbering, bars that keep their lanes. It only puts the
/// pieces together; each one's file has its rules.
class CatalogueStore extends CatalogueReads
    with
        Transactions,
        PlaceWrites,
        LaneWrites,
        ScheduleWrites,
        PlanWrites,
        ArchiveWrites,
        DeleteWrites,
        StageWrites,
        PresetWrites,
        WorkWrites,
        CutWrites,
        TaskWrites,
        StatusWrites,
        WaitingWrites,
        EventWrites {
  CatalogueStore(super.db, {super.clock});

  /// Remembers [taskId] as the timer's target; null forgets it.
  void setTimerTarget(int? taskId) => settings.timerTargetId = taskId;
}
