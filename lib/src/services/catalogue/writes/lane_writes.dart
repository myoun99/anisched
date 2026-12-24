import '../../../models/lanes.dart';
import '../../../models/progress.dart';
import '../values.dart';
import 'place_writes.dart';

/// The lanes themselves (the work tab's lines) and the user's row order.
mixin LaneWrites on PlaceWrites {
  // The lane count and names live in the settings (parallel_lanes,
  // lane_names); these keep them, and the pins, in step.

  /// Lets one bar be placed automatically again.
  void unpinLane(String key) => writePin(key, null);

  /// Lets every bar be placed automatically again.
  void clearLanePins() => db
    ..execute('DELETE FROM lane_pins;')
    ..execute('UPDATE plan_spans SET lane = NULL;');

  /// Adds a lane at the end; answers its index.
  int addLane({String? name}) => transaction(() {
    // Bars held past the lanes stay on the overflow rows.
    final count = settings.parallelLanes;
    db
      ..execute('UPDATE lane_pins SET lane = ? WHERE lane >= ?;', [
        overflowPin,
        count,
      ])
      ..execute('UPDATE plan_spans SET lane = ? WHERE lane >= ?;', [
        overflowPin,
        count,
      ]);
    final names = [...settings.laneNames, textOrNull(name)];
    settings
      ..parallelLanes = names.length
      ..laneNames = names;
    return names.length - 1;
  });

  /// Removes lane [index]: bars pinned to it are let go, bars pinned to
  /// later lanes move down one. The last lane cannot go.
  void removeLane(int index) => transaction(() {
    final names = settings.laneNames;
    RangeError.checkValidIndex(index, names, 'index');
    if (names.length == 1) throw StateError('The last lane cannot go.');
    db
      ..execute('DELETE FROM lane_pins WHERE lane = ?;', [index])
      ..execute(
        'UPDATE lane_pins SET lane = lane - 1 WHERE lane > ? AND lane < ?;',
        [index, overflowPin],
      )
      ..execute('UPDATE plan_spans SET lane = NULL WHERE lane = ?;', [index])
      ..execute(
        'UPDATE plan_spans SET lane = lane - 1 WHERE lane > ? AND lane < ?;',
        [index, overflowPin],
      );
    names.removeAt(index);
    settings
      ..parallelLanes = names.length
      ..laneNames = names;
  });

  /// Names lane [index]; null or blank leaves it unnamed.
  void renameLane(int index, String? name) {
    final names = settings.laneNames;
    RangeError.checkValidIndex(index, names, 'index');
    names[index] = textOrNull(name);
    settings.laneNames = names;
  }

  /// Saves the user's drag order: [groupKeys] (from [PartGroup.key]) in
  /// display order, replacing any earlier order. Units not listed fall
  /// after the listed ones, by deadline.
  void setGroupOrder(List<String> groupKeys) => transaction(() {
    db.execute('DELETE FROM group_order;');
    for (var i = 0; i < groupKeys.length; i++) {
      db.execute(
        'INSERT OR IGNORE INTO group_order (group_key, position) VALUES (?, ?);',
        [groupKeys[i], i],
      );
    }
  });

  /// "Sort automatically": drops the drag order, back to deadline order.
  void clearGroupOrder() => db.execute('DELETE FROM group_order;');
}
