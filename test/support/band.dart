import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// A banded view's band is a sliver (only its rows in sight are built):
/// where it starts and ends on screen, top to bottom.
({double top, double bottom}) bandEdges(WidgetTester t, Finder band) {
  final sliver = t.renderObject<RenderSliver>(band);
  final top = MatrixUtils.transformPoint(
    sliver.getTransformTo(null),
    Offset.zero,
  ).dy;
  return (top: top, bottom: top + sliver.geometry!.paintExtent);
}
