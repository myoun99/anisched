/// The charts of the timeline and the work tab — one board for both, in
/// parts by subject: what the tabs share around their rows (chart_frame),
/// the days shown ([ChartWindow], controllers/chart_window), moving
/// them (chart_controls), what the days look like (chart_days), the board
/// and its layers (chart_board), a bar (chart_bar), the month view
/// (chart_month) and the part-day slide (chart_slide).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../core/size_class.dart';
import '../../controllers/chart_days.dart';
import '../../controllers/chart_window.dart';
import '../../controllers/unit_actions.dart' show startOfDay;
import '../frame.dart';
import '../kept.dart';
import '../../models/progress.dart';
import '../../services/device_settings.dart';
import '../theme.dart';
import '../widgets.dart';
import '../text/strings.dart';
import '../fit_text.dart';
import '../format.dart';
import '../hold_drag.dart';
import '../palette.dart';

// The charts' days and shared state are the controllers'.
export '../../controllers/chart_days.dart';
export '../../controllers/chart_window.dart';
// The charts' span is the device's choice: its enum comes with the charts.
export '../../services/device_settings.dart'
    show ChartPeriod, RulerRows, defaultRulerRows;

part 'chart_controls.dart';
part 'chart_days.dart';
part 'chart_board.dart';
part 'chart_frame.dart';
part 'chart_bar.dart';
part 'chart_month.dart';
part 'chart_slide.dart';

/// Paint counts per chart layer, for tests that pin which layer redraws.
@visibleForTesting
abstract final class ChartPaints {
  static int background = 0;
  static int today = 0;
  static int preview = 0;
  static int barBuilds = 0;

  static void reset() => background = today = preview = barBuilds = 0;
}
