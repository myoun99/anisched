import 'package:flutter/material.dart';

import 'instant.dart';
import 'text/strings.dart';
import 'theme.dart';

/// The app's one editor of a list of names, a line each: its number (or
/// a grip to drag it by), the name typed in place, ✕ to drop it, and an
/// empty line at the end that takes the next. The register's item
/// lists ([ItemLines]), a preset's and a role's stages (settings) are
/// all this.
///
/// The list is the caller's: read through [count] and [nameAt], changed
/// through [onRename], [onAdd], [onRemove] and — only then can lines be
/// dragged — [onMove].
class NameLines extends StatefulWidget {
  const NameLines({
    super.key,
    required this.id,
    required this.count,
    required this.nameAt,
    required this.onRename,
    required this.onAdd,
    required this.onRemove,
    this.onMove,
    this.tools,
    this.below,
    this.nameShown,
  });

  /// Keys its lines and fields (`item-<id>-<n>`, `item-<id>-<n>-name`,
  /// `item-<id>-<n>-drop`, `item-<id>-new-name`).
  final String id;

  final int count;
  final String Function(int i) nameAt;
  final void Function(int i, String name) onRename;
  final void Function(String name) onAdd;
  final void Function(int i) onRemove;

  /// A line dragged from [from] to before [to]; null: the lines keep
  /// their order and show their numbers.
  final void Function(int from, int to)? onMove;

  /// More buttons on line [i], before its ✕.
  final List<Widget> Function(int i)? tools;

  /// Something under line [i] (its details, open); null: nothing.
  final Widget? Function(int i)? below;

  /// How a stored name reads on screen while its field is not being
  /// typed in (a seeded stage in the screen's language); null: as is.
  final String Function(String name)? nameShown;

  @override
  State<NameLines> createState() => _NameLinesState();
}

class _NameLinesState extends State<NameLines> {
  final _names = <TextEditingController>[];
  final _blank = TextEditingController();
  final _blankFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(NameLines old) {
    super.didUpdateWidget(old);
    _sync();
  }

  String _shown(String name) => widget.nameShown?.call(name) ?? name;

  /// One field a line, holding its name (a reset, an undo or a drag
  /// swaps the list under them).
  void _sync() {
    while (_names.length > widget.count) {
      _names.removeLast().dispose();
    }
    for (var i = 0; i < widget.count; i++) {
      if (i == _names.length) _names.add(TextEditingController());
      final name = widget.nameAt(i);
      // A field being typed in holds what was typed, not its reading.
      if (_names[i].text != name && _names[i].text != _shown(name)) {
        _names[i].text = _shown(name);
      }
    }
  }

  @override
  void dispose() {
    for (final c in _names) {
      c.dispose();
    }
    _blank.dispose();
    _blankFocus.dispose();
    super.dispose();
  }

  /// The empty line typed in: it becomes a line, and the empty one is
  /// below it again, still focused.
  void _take(String text) {
    if (text.isEmpty) return;
    _blank.clear();
    widget.onAdd(text);
    _blankFocus.requestFocus();
  }

  Widget _field(
    AppColors c,
    TextEditingController ctl,
    Key key, {
    FocusNode? focus,
    ValueChanged<String>? onChanged,
    String? hint,
  }) => Expanded(
    child: TextField(
      key: key,
      controller: ctl,
      focusNode: focus,
      onChanged: onChanged,
      onTapOutside: unfocusOutside,
      decoration: InputDecoration(
        isDense: true,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        hintText: hint,
        hintStyle: TextStyle(color: c.faint),
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
      ),
    ),
  );

  Widget _lead(AppColors c, int i, {bool grip = false}) => SizedBox(
    width: 18,
    child: grip
        ? ReorderableDragStartListener(
            key: Key('item-${widget.id}-$i-grip'),
            index: i,
            child: Icon(Icons.drag_indicator, size: 16, color: c.faint),
          )
        : Text(
            '${i + 1}',
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 11, color: c.faint),
          ),
  );

  Widget _line(AppColors c, int i) {
    final below = widget.below?.call(i);
    final row = Row(
      key: Key('item-${widget.id}-$i'),
      spacing: 8,
      children: [
        _lead(c, i, grip: widget.onMove != null),
        _field(
          c,
          _names[i],
          Key('item-${widget.id}-$i-name'),
          onChanged: (v) => widget.onRename(i, v),
        ),
        ...?widget.tools?.call(i),
        IconButton(
          key: Key('item-${widget.id}-$i-drop'),
          tooltip: S.takeOut.t,
          visualDensity: VisualDensity.compact,
          icon: Icon(Icons.close, size: 16, color: c.faint),
          onPressed: () {
            _names.removeAt(i).dispose();
            widget.onRemove(i);
          },
        ),
      ],
    );
    return Column(
      // The line is its field: a drag moves both.
      key: ObjectKey(_names[i]),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (i > 0) Divider(height: 1, color: c.line),
        row,
        ?below,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final move = widget.onMove;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.panel,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (move == null)
              for (var i = 0; i < widget.count; i++) _line(c, i)
            else
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: widget.count,
                itemBuilder: (context, i) => _line(c, i),
                onReorderItem: (from, to) {
                  _names.insert(to, _names.removeAt(from));
                  move(from, to);
                },
              ),
            if (widget.count > 0) Divider(height: 1, color: c.line),
            Row(
              key: Key('item-${widget.id}-new'),
              spacing: 8,
              children: [
                _lead(c, widget.count),
                _field(
                  c,
                  _blank,
                  Key('item-${widget.id}-new-name'),
                  focus: _blankFocus,
                  hint: S.name.t,
                  onChanged: _take,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
