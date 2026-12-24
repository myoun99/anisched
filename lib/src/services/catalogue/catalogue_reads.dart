import 'catalogue_db.dart';
import 'reads/archive_reads.dart';
import 'reads/board_reads.dart';
import 'reads/cut_reads.dart';
import 'reads/dashboard_reads.dart';
import 'reads/device_reads.dart';
import 'reads/due_reads.dart';
import 'reads/event_reads.dart';
import 'reads/pace_reads.dart';
import 'reads/plan_reads.dart';
import 'reads/preset_reads.dart';
import 'reads/stats_reads.dart';
import 'reads/task_reads.dart';
import 'reads/timer_reads.dart';
import 'reads/work_reads.dart';
import 'reads/work_time_reads.dart';

/// Every read of the catalogue, and no write: what the background reader
/// answers from. Each piece's file has what it reads.
class CatalogueReads extends CatalogueDb
    with
        WorkReads,
        CutReads,
        PresetReads,
        PlanReads,
        TaskReads,
        DueReads,
        EventReads,
        TimerReads,
        WorkTimeReads,
        PaceReads,
        StatsReads,
        BoardReads,
        DashboardReads,
        ArchiveReads,
        DeviceReads {
  CatalogueReads(super.db, {super.clock});
}
