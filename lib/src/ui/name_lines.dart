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
    this.renameOnLeave = false,
    this.error,
    this.dropTip,
  });

  /// What ✕ does to line [i], as its tooltip; null: 「빼기」.
  final String Function(int i)? dropTip;

  /// A line's name refused ([count] for the empty line): said in red
  /// under it; null: none.
  final ({int line, String text})? error;

  /// False — a draft kept by the caller: [onRename] hears every
  /// keystroke, and the empty line becomes a line ([onAdd]) at its first
  /// letter, typed on in the same field. True — each change a write:
  /// both only as the field is left or Enter is pressed.
  final bool renameOnLeave;

  /// Keys its lines and fields (`item-<id>-<n>`, `item-<id>-<n>-name`,
  /// `item-<id>-<n>-drop`); the empty line at the end is line [count]
  /// (`item-<id>-new` marks it).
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

/// One line's field: what is typed and where the typing is.
class _Field {
  final ctl = TextEditingController();
  final focus = FocusNode();

  void dispose() {
    ctl.dispose();
    focus.dispose();
  }
}

class _NameLinesState extends State<NameLines> {
  /// A field a line, and one more: the empty line at the end. A line
  /// keeps its field through a drag, a drop above it, and — the empty
  /// line named — as it becomes a line (the typing goes on in it, an
  /// input method's unfinished letter with it).
  final _fields = <_Field>[];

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

  /// The empty line's field just named ([_left]), until the list has
  /// it as a line.
  _Field? _named;

  void _sync() {
    _named = null;
    while (_fields.length > widget.count + 1) {
      _fields.removeLast().dispose();
    }
    while (_fields.length < widget.count + 1) {
      _fields.add(_Field());
    }
    for (var i = 0; i < widget.count; i++) {
      final name = widget.nameAt(i);
      final ctl = _fields[i].ctl;
      // A field being typed in holds what was typed, not its reading.
      if (ctl.text != name &&
          ctl.text.trim() != name &&
          ctl.text != _shown(name)) {
        ctl.text = _shown(name);
      }
    }
  }

  @override
  void dispose() {
    for (final f in _fields) {
      f.dispose();
    }
    super.dispose();
  }

  bool get _onLeave => widget.renameOnLeave;

  /// Field [i] typed in (a draft): a line renamed, or the empty line
  /// given its first letter — a line from now on, the same field.
  void _typed(int i, String text) {
    if (i < widget.count) return widget.onRename(i, text);
    if (text.trim().isNotEmpty) widget.onAdd(text);
  }

  /// Field [i] left, or Enter pressed in it ([enter]), where each
  /// change is a write: a line renamed (emptied: its name back), the
  /// empty line named. After Enter the typing goes on in the empty line.
  void _left(int i, {bool enter = false}) {
    if (i >= _fields.length) return;
    final ctl = _fields[i].ctl;
    final text = ctl.text.trim();
    if (i == widget.count) {
      if (text.isEmpty) return;
      // Enter also leaves the field: named once.
      if (_onLeave && _named != _fields[i]) {
        _named = _fields[i];
        widget.onAdd(text);
      }
    } else if (_onLeave) {
      final name = widget.nameAt(i);
      if (text.isEmpty) {
        ctl.text = _shown(name);
      } else if (text != name && text != _shown(name)) {
        widget.onRename(i, text);
      }
    }
    if (enter) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fields.last.focus.requestFocus();
      });
    }
  }

  Widget _field(AppColors c, int i) {
    final f = _fields[i];
    return Expanded(
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (has) {
          if (!has) _left(_fields.indexOf(f));
        },
        child: TextField(
          key: Key('item-${widget.id}-$i-name'),
          controller: f.ctl,
          focusNode: f.focus,
          onChanged: _onLeave ? null : (v) => _typed(_fields.indexOf(f), v),
          onSubmitted: (_) => _left(_fields.indexOf(f), enter: true),
          onTapOutside: unfocusOutside,
          decoration: InputDecoration(
            isDense: true,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            hintText: i == widget.count ? S.name.t : null,
            hintStyle: TextStyle(color: c.faint),
            contentPadding: const EdgeInsets.symmetric(vertical: 8),
          ),
        ),
      ),
    );
  }

  Widget _lead(AppColors c, int i, {bool grip = false}) => SizedBox(
    // The line's own key, on a leaf: the line above it is keyed by its
    // field, which must not change as the empty line becomes a line.
    key: Key(
      i == widget.count ? 'item-${widget.id}-new' : 'item-${widget.id}-$i',
    ),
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
    final line = i < widget.count;
    return Column(
      // The line is its field: a drag moves both.
      key: ObjectKey(_fields[i]),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (i > 0) Divider(height: 1, color: c.line),
        Row(
          spacing: 8,
          children: [
            _lead(c, i, grip: line && widget.onMove != null),
            _field(c, i),
            if (line) ...?widget.tools?.call(i),
            if (line)
              IconButton(
                key: Key('item-${widget.id}-$i-drop'),
                tooltip: widget.dropTip?.call(i) ?? S.takeOut.t,
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close, size: 16, color: c.faint),
                onPressed: () {
                  _fields.removeAt(i).dispose();
                  widget.onRemove(i);
                },
              ),
          ],
        ),
        if (widget.error case (line: final at, :final text) when at == i)
          Padding(
            key: Key('item-${widget.id}-$i-error'),
            padding: const EdgeInsets.fromLTRB(26, 0, 0, 6),
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        if (line) ?widget.below?.call(i),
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
              for (var i = 0; i <= widget.count; i++) _line(c, i)
            else ...[
              ReorderableListView.builder(
                // Laid inside the screen's own scroll: never its primary
                // controller (a scrollbar on two lists at once).
                primary: false,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: widget.count,
                itemBuilder: (context, i) => _line(c, i),
                onReorderItem: (from, to) {
                  _fields.insert(to, _fields.removeAt(from));
                  move(from, to);
                },
              ),
              _line(c, widget.count),
            ],
          ],
        ),
      ),
    );
  }
}
