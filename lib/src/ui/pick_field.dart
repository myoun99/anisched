import 'dart:async';

import 'package:flutter/material.dart';

import 'color_pick.dart';
import 'fit_text.dart';
import 'instant.dart';
import 'theme.dart';
import 'text/strings.dart';
import 'notice.dart';
import 'widgets.dart';

/// One choice in a [PickField] list.
typedef PickOption<T> = ({T value, String title, String? note});

/// Tools on each line of a pick list of what is registered (the register
/// screen's clients, works, episodes and parts): rename in the line,
/// delete — greyed while it is used ([inUse]) — and, for a kind with
/// colours, recolour. One set for every such list ([PresetLine]).
class PresetTools<T> {
  const PresetTools({
    required this.rename,
    required this.delete,
    required this.inUse,
    this.colorOf,
    this.recolor,
    this.uncolor,
    this.onUndo,
    this.editable,
    this.extras,
    this.keptWhy,
  });

  /// Why a line in use cannot be deleted (its delete's tooltip); null:
  /// 「사용 중」.
  final String Function(T value)? keptWhy;

  /// More buttons on a line, before its rename (a preset's ★).
  final List<Widget> Function(T value)? extras;

  /// Lines that take the tools; null: all (a 「none」 line takes none).
  final bool Function(T value)? editable;

  final void Function(T value, String name) rename;
  final void Function(T value) delete;
  final bool Function(T value) inUse;

  /// The line's colour, and setting it; null: a kind without colours.
  /// Null for a line with none set (it shows an empty square).
  final Color? Function(T value)? colorOf;
  final void Function(T value, Color color)? recolor;

  /// Takes the line's own colour away (a work may have none: it then
  /// shows its client's); null: a kind that always has one.
  final void Function(T value)? uncolor;

  /// The app's undo, offered after a delete.
  final VoidCallback? onUndo;
}

/// A field that picks one existing item or makes a new one, in the way
/// accounting apps pick a client (freee's 取引先): tapping opens the
/// [showCenteredPicker] list of what is registered, searchable, with
/// 「+ 새로 만들기」 at the bottom that makes the typed name on the spot.
class PickField<T> extends StatelessWidget {
  const PickField({
    super.key,
    required this.label,
    required this.value,
    required this.search,
    required this.onPicked,
    this.onCreate,
    this.enabled = true,
    this.width = 220,
    this.current,
    this.tools,
    this.createWith,
  });

  /// Rename, delete and recolour on each line of the list; null: none.
  final PresetTools<T>? tools;

  /// Beside 「새로 만들기」: how the new one is made (a work's stage
  /// list); null: nothing.
  final Widget? createWith;

  /// The picked item's value, so the list opens centred on it.
  final T? current;

  final String label;

  /// What is picked now, as shown; null shows a dash.
  final String? value;

  /// Options matching the typed text (empty text: the usual list).
  final Future<List<PickOption<T>>> Function(String query) search;
  final ValueChanged<PickOption<T>> onPicked;

  /// Makes a new item from the typed name; null hides 「새로 만들기」.
  final Future<PickOption<T>?> Function(String name)? onCreate;
  final bool enabled;
  final double width;

  Future<void> _open(BuildContext context) async {
    final picked = await showCenteredPicker<T>(
      context: context,
      title: label,
      search: search,
      current: current,
      onCreate: onCreate,
      tools: tools,
      createWith: createWith,
    );
    if (picked != null) onPicked(picked);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: c.muted)),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: enabled ? () => _open(context) : null,
            child: Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: enabled ? c.panel : c.panelAlt,
                border: Border.all(color: c.line),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      value ?? '—',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: value == null ? c.faint : null),
                    ),
                  ),
                  Icon(Icons.arrow_drop_down, size: 20, color: c.muted),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// THE way the app picks from a list that has a value now — like a date
/// picker: the list in its own order (cut names naturally sorted …) with
/// the current item in the middle, marked, so the next one is right under
/// it. Optional search and 「+ 새로 만들기」. Used by every pick: the
/// register fields, the time bar's cut, title and episode.
Future<PickOption<T>?> showCenteredPicker<T>({
  required BuildContext context,
  required String title,
  required Future<List<PickOption<T>>> Function(String query) search,
  T? current,
  Future<PickOption<T>?> Function(String name)? onCreate,
  bool searchable = true,
  PresetTools<T>? tools,
  Widget? createWith,
}) => showInstantDialog<PickOption<T>>(
  context: context,
  builder: (_) => _PickDialog<T>(
    title: title,
    search: search,
    current: current,
    onCreate: onCreate,
    searchable: searchable,
    tools: tools,
    createWith: createWith,
  ),
);

class _PickDialog<T> extends StatefulWidget {
  const _PickDialog({
    required this.title,
    required this.search,
    this.current,
    this.onCreate,
    this.searchable = true,
    this.tools,
    this.createWith,
  });

  final PresetTools<T>? tools;
  final Widget? createWith;
  final String title;
  final Future<List<PickOption<T>>> Function(String query) search;
  final T? current;
  final Future<PickOption<T>?> Function(String name)? onCreate;
  final bool searchable;

  @override
  State<_PickDialog<T>> createState() => _PickDialogState<T>();
}

class _PickDialogState<T> extends State<_PickDialog<T>> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  List<PickOption<T>> _options = const [];
  int _asked = 0;
  final _scroll = ScrollController();
  bool _centred = false;

  static const _row = 44.0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Once, after the list first shows: the current item to the middle.
  void _centre() {
    if (_centred || widget.current == null) return;
    final i = _options.indexWhere((o) => o.value == widget.current);
    if (i < 0) return;
    _centred = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final p = _scroll.position;
      final to = (i * _row - (p.viewportDimension - _row) / 2).clamp(
        0.0,
        p.maxScrollExtent,
      );
      _scroll.jumpTo(to);
    });
  }

  Future<void> _load() async {
    final n = ++_asked;
    final o = await widget.search(_query.text.trim());
    if (mounted && n == _asked) {
      setState(() => _options = o);
      _centre();
    }
  }

  Future<void> _create() async {
    final name = _query.text.trim();
    if (name.isEmpty) {
      _focus.requestFocus();
      return;
    }
    final made = await widget.onCreate!(name);
    if (mounted && made != null) Navigator.of(context).pop(made);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final typed = _query.text.trim();
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380, maxHeight: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.searchable)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Text(
                  widget.title,
                  style: TextStyle(fontSize: 12, color: c.muted),
                ),
              ),
            if (widget.searchable)
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  onTapOutside: unfocusOutside,
                  key: const Key('pick-search'),
                  controller: _query,
                  focusNode: _focus,
                  // Typing first only when nothing is picked yet; otherwise
                  // the list (and the next item) comes first.
                  autofocus: widget.current == null,
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search, size: 18),
                    hintText: widget.title,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) {
                    setState(() {});
                    unawaited(_load());
                  },
                  onSubmitted: (_) {
                    if (_options.length == 1) {
                      Navigator.of(context).pop(_options.single);
                    }
                  },
                ),
              ),
            Flexible(
              child: ListView.builder(
                controller: _scroll,
                shrinkWrap: true,
                itemExtent: _row,
                itemCount: _options.length,
                itemBuilder: (context, i) {
                  final o = _options[i];
                  final now =
                      widget.current != null && o.value == widget.current;
                  if (widget.tools case final tools?) {
                    return PresetLine(
                      key: now
                          ? const Key('pick-current')
                          : Key('pick-option-$i'),
                      option: o,
                      current: now,
                      tools: tools,
                      onPick: () => Navigator.of(context).pop(o),
                      onChanged: _load,
                    );
                  }
                  return Material(
                    color: now ? c.selected : Colors.transparent,
                    child: ListTile(
                      key: now
                          ? const Key('pick-current')
                          : Key('pick-option-$i'),
                      dense: true,
                      title: FitText(
                        o.title,
                        style: TextStyle(
                          fontWeight: now ? FontWeight.w700 : null,
                        ),
                      ),
                      trailing: o.note == null
                          ? null
                          : ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 140),
                              child: FitText(
                                o.note!,
                                textAlign: TextAlign.right,
                                style: TextStyle(color: c.muted),
                              ),
                            ),
                      onTap: () => Navigator.of(context).pop(o),
                    ),
                  );
                },
              ),
            ),
            if (widget.onCreate != null)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: c.line)),
                ),
                child: ListTile(
                  key: const Key('pick-create'),
                  dense: true,
                  leading: const Icon(Icons.add, size: 18),
                  title: Text(
                    typed.isEmpty
                        ? S.createNew.t
                        : S.createNamed.f({'name': typed}),
                  ),
                  trailing: widget.createWith,
                  onTap: _create,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One line of a pick list with its tools ([PresetTools]): the name
/// (tap: pick it), then icons alone — colour (a dot of it), rename,
/// delete. Rename edits the name in the line (Enter or a tap outside
/// saves); delete is greyed while the item is used, and offers an undo.
class PresetLine<T> extends StatefulWidget {
  const PresetLine({
    super.key,
    required this.option,
    required this.tools,
    required this.onPick,
    required this.onChanged,
    this.current = false,
  });

  final PickOption<T> option;
  final PresetTools<T> tools;
  final VoidCallback onPick;

  /// After a rename or delete: the list reads again.
  final VoidCallback onChanged;
  final bool current;

  @override
  State<PresetLine<T>> createState() => _PresetLineState<T>();
}

class _PresetLineState<T> extends State<PresetLine<T>> {
  TextEditingController? _name;

  void _save() {
    final name = _name?.text.trim() ?? '';
    _name?.dispose();
    setState(() => _name = null);
    if (name.isEmpty || name == widget.option.title) return;
    widget.tools.rename(widget.option.value, name);
    widget.onChanged();
  }

  void _delete() {
    final tools = widget.tools;
    tools.delete(widget.option.value);
    widget.onChanged();
    final undo = tools.onUndo;
    showNotice(
      context,
      '${S.remove.t} · ${widget.option.title}',
      key: const Key('preset-deleted'),
      action: undo == null
          ? null
          : (
              label: S.undoDrop.t,
              onPressed: undo,
              key: const Key('preset-undo'),
            ),
    );
  }

  @override
  void dispose() {
    _name?.dispose();
    super.dispose();
  }

  Widget _icon(
    String key,
    IconData icon,
    String tip,
    VoidCallback? onTap, {
    Widget? child,
  }) => IconButton(
    key: Key('$key-${widget.option.value}'),
    tooltip: tip,
    onPressed: onTap,
    icon: child ?? Icon(icon, size: 18),
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints.tightFor(width: 32, height: 32),
    padding: EdgeInsets.zero,
  );

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final o = widget.option;
    final tools = widget.tools;
    final used = tools.inUse(o.value);
    final name = _name;
    final edits = tools.editable?.call(o.value) ?? true;
    final colour = tools.colorOf?.call(o.value);
    return Material(
      color: widget.current ? c.selected : Colors.transparent,
      child: InkWell(
        onTap: name == null ? widget.onPick : null,
        child: Padding(
          padding: const EdgeInsets.only(left: 16, right: 6),
          child: Row(
            spacing: 2,
            children: [
              Expanded(
                child: name != null
                    ? TextField(
                        key: Key('preset-name-${o.value}'),
                        controller: name,
                        autofocus: true,
                        style: const TextStyle(fontSize: 14),
                        decoration: const InputDecoration(isDense: true),
                        onSubmitted: (_) => _save(),
                        onTapOutside: (_) => _save(),
                      )
                    : FitText(
                        o.title,
                        style: TextStyle(
                          fontWeight: widget.current ? FontWeight.w700 : null,
                        ),
                      ),
              ),
              if (o.note case final n? when name == null)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 90),
                  child: FitText(
                    n,
                    textAlign: TextAlign.right,
                    style: TextStyle(color: c.muted),
                  ),
                ),
              if (edits && tools.colorOf != null && tools.recolor != null)
                ColorPickButton(
                  menuKey: Key('preset-color-${o.value}'),
                  color: colour,
                  onPicked: (col) {
                    tools.recolor!(o.value, col);
                    widget.onChanged();
                  },
                  onCleared: tools.uncolor == null
                      ? null
                      : () {
                          tools.uncolor!(o.value);
                          widget.onChanged();
                        },
                ),
              if (edits && name == null) ...?tools.extras?.call(o.value),
              if (edits) ...[
                _icon(
                  'preset-rename',
                  Icons.edit_outlined,
                  S.name.t,
                  () => setState(
                    () => _name = TextEditingController(text: o.title),
                  ),
                ),
                // In use: greyed, its tooltip says why.
                Tooltip(
                  message: used
                      ? tools.keptWhy?.call(o.value) ?? S.inUse.t
                      : S.remove.t,
                  child: _icon(
                    'preset-delete',
                    Icons.delete_outline,
                    '',
                    used ? null : _delete,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A small dialog asking for one name (a cut added or renamed by hand).
///
/// [prefix]: a number's notation (`C`, `#`) shown faint before the field,
/// never part of what is typed — the field holds the value alone (12,
/// 12A); the store writes it in the document's style.
Future<String?> askName(
  BuildContext context, {
  required String title,
  String initial = '',
  String? prefix,
  String? suffix,
  IconData icon = Icons.edit_outlined,
}) => showInstantDialog<String>(
  context: context,
  builder: (_) => _NameDialog(
    title: title,
    initial: initial,
    prefix: prefix,
    suffix: suffix,
    icon: icon,
  ),
);

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initial,
    required this.icon,
    this.prefix,
    this.suffix,
  });

  /// Faint words before and after the field (a cut's 「C」, a file's
  /// 「.anisched」): shown, never part of what is typed.
  final String? prefix;
  final String? suffix;
  final IconData icon;

  final String title;
  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _ctl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: DialogTitle(widget.icon, widget.title),
    content: TextField(
      onTapOutside: unfocusOutside,
      key: const Key('name-input'),
      controller: _ctl,
      autofocus: true,
      decoration: InputDecoration(
        prefixText: widget.prefix,
        prefixStyle: TextStyle(color: AppColors.of(context).faint),
        suffixText: widget.suffix,
        suffixStyle: TextStyle(color: AppColors.of(context).faint),
      ),
      onSubmitted: (v) => Navigator.of(context).pop(v),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(S.cancel.t),
      ),
      FilledButton(
        key: const Key('name-ok'),
        onPressed: () => Navigator.of(context).pop(_ctl.text),
        child: Text(S.ok.t),
      ),
    ],
  );
}
