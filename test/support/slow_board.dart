import 'dart:async';

import 'package:anisched/src/models/dashboard.dart';
import 'package:anisched/src/models/lanes.dart';
import 'package:anisched/src/services/catalogue_reader.dart';

/// A reader whose board waits behind [gate]: the time a real document
/// takes to answer after a write.
class SlowBoard extends SyncCatalogueReader {
  SlowBoard(super.store);

  Completer<void>? gate;

  @override
  Future<ScheduleBoard> board({
    bool includeDone = false,
    bool includeHandedOff = false,
    bool includeArchived = false,
    CalendarBasis basis = CalendarBasis.work,
  }) async {
    await gate?.future;
    return super.board(
      includeDone: includeDone,
      includeHandedOff: includeHandedOff,
      includeArchived: includeArchived,
      basis: basis,
    );
  }
}
