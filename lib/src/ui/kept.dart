import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// A row kept as it was built while everything it is made [of] is the
/// same as last time — a card the document handed back unchanged (the
/// same object), its signals, whether it is open or picked, the minute.
/// A write then rebuilds the rows it touched, not the whole list.
///
/// [of] must name everything the row shows that does not come from the
/// surroundings ([BuildContext]): what [builder] reads from its context
/// (theme, media) is followed by itself.
class Kept extends StatefulWidget {
  const Kept({super.key, required this.of, required this.builder});

  /// Compared one by one: the same object, or equal (numbers, words,
  /// records), or lists equal item by item.
  final List<Object?> of;
  final WidgetBuilder builder;

  /// A value for [of] that is never the same twice: the row is built
  /// every time (an open row's details read more than its card).
  static Object always() => Object();

  @override
  State<Kept> createState() => _KeptState();
}

class _KeptState extends State<Kept> {
  Widget? _built;

  static bool _same(Object? a, Object? b) =>
      identical(a, b) || a == b || (a is List && b is List && listEquals(a, b));

  @override
  void didUpdateWidget(Kept old) {
    super.didUpdateWidget(old);
    final a = old.of;
    final b = widget.of;
    if (a.length != b.length) {
      _built = null;
      return;
    }
    for (var i = 0; i < a.length; i++) {
      if (!_same(a[i], b[i])) {
        _built = null;
        return;
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _built = null;
  }

  @override
  Widget build(BuildContext context) => _built ??= widget.builder(context);
}
