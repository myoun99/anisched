import 'package:flutter/material.dart';

import '../controllers/registration.dart';
import '../models/catalogue.dart';
import 'cut_add_tools.dart';
import 'instant.dart';
import 'name_lines.dart';
import 'text/strings.dart';
import 'theme.dart';
import 'widgets.dart';

/// One line of an item stage's list as typed (the register screen's
/// 「등록할 콘티」, 「등록할 캐릭터디자인」): its name, and on opening the
/// line its own rate and memo.
class ItemLine {
  ItemLine([this.label = '']);

  String label;

  /// In the currency's smallest unit; null takes the episode's rate.
  int? rate;
  String memo = '';

  ItemLine copy() => ItemLine(label)
    ..rate = rate
    ..memo = memo;

  /// What registering takes; null for a line with no name.
  ItemEntry? get entry => label.trim().isEmpty
      ? null
      : ItemEntry(
          label.trim(),
          rate: rate == null ? null : Rate(RateUnit.fixed, rate!),
          memo: memo.trim().isEmpty ? null : memo.trim(),
        );
}

/// An item stage's lines, one name each (유저 2026-11-29): a number, the
/// name, ✕ to drop it; an empty line at the end takes the next. A line's
/// ⌄ opens its rate and memo under it (shut at first). Every item stage
/// on the register screen is this one widget, under its own title.
class ItemLines extends StatefulWidget {
  const ItemLines({
    super.key,
    required this.id,
    required this.lines,
    required this.onChanged,
  });

  /// Keys its fields (`item-<id>-<n>`).
  final String id;

  /// The lines, owned by the screen and changed in place.
  final List<ItemLine> lines;
  final VoidCallback onChanged;

  @override
  State<ItemLines> createState() => _ItemLinesState();
}

class _ItemLinesState extends State<ItemLines> {
  int? _open;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final lines = widget.lines;
    if (_open != null && _open! >= lines.length) _open = null;
    void changed() {
      setState(() {});
      widget.onChanged();
    }

    return NameLines(
      id: widget.id,
      count: lines.length,
      nameAt: (i) => lines[i].label,
      onRename: (i, v) {
        lines[i].label = v;
        widget.onChanged();
      },
      onAdd: (text) {
        lines.add(ItemLine(text));
        changed();
      },
      onRemove: (i) {
        lines.removeAt(i);
        if (_open == i) _open = null;
        changed();
      },
      tools: (i) => [
        IconButton(
          key: Key('item-${widget.id}-$i-open'),
          tooltip: '${S.rate.t} · ${S.memo.t}',
          visualDensity: VisualDensity.compact,
          icon: Icon(
            _open == i ? Icons.expand_less : Icons.expand_more,
            size: 18,
            color: lines[i].rate != null || lines[i].memo.isNotEmpty
                ? null
                : c.faint,
          ),
          onPressed: () => setState(() => _open = _open == i ? null : i),
        ),
      ],
      below: (i) => _open == i ? _details(context, i, lines[i]) : null,
    );
  }

  /// A line's rate (blank: the episode's) and memo.
  Widget _details(BuildContext context, int i, ItemLine line) => Padding(
    key: Key('item-${widget.id}-$i-details'),
    padding: const EdgeInsets.fromLTRB(26, 2, 0, 8),
    child: Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _LineField(
          fieldKey: Key('item-${widget.id}-$i-rate'),
          label: S.rate.t,
          initial: line.rate?.toString() ?? '',
          digits: true,
          width: 90,
          onChanged: (v) {
            line.rate = int.tryParse(v);
            widget.onChanged();
          },
        ),
        _LineField(
          fieldKey: Key('item-${widget.id}-$i-memo'),
          label: S.memo.t,
          initial: line.memo,
          width: 180,
          onChanged: (v) {
            line.memo = v;
            widget.onChanged();
          },
        ),
      ],
    ),
  );
}

/// A small labelled pill field for a line's rate or memo.
class _LineField extends StatefulWidget {
  const _LineField({
    required this.fieldKey,
    required this.label,
    required this.initial,
    required this.width,
    required this.onChanged,
    this.digits = false,
  });

  final Key fieldKey;
  final String label;
  final String initial;
  final double width;
  final bool digits;
  final ValueChanged<String> onChanged;

  @override
  State<_LineField> createState() => _LineFieldState();
}

class _LineFieldState extends State<_LineField> {
  late final _ctl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Text(widget.label, style: TextStyle(fontSize: 12, color: c.muted)),
        // The register's pill, as its cut fields are.
        PillBox(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: PillField(
            fieldKey: widget.fieldKey,
            controller: _ctl,
            width: widget.width,
            digits: widget.digits,
            onChanged: widget.onChanged,
          ),
        ),
      ],
    );
  }
}

/// 「콘티 추가」, 「캐릭터디자인 추가」 on an item card: the register
/// screen's lines ([ItemLines]) in a small window; the named lines, or
/// null when cancelled.
Future<List<ItemEntry>?> askNewItems(
  BuildContext context, {
  required String stage,
  required String title,
}) => showInstantDialog<List<ItemEntry>>(
  context: context,
  builder: (_) => _AddItems(stage: stage, title: title),
);

class _AddItems extends StatefulWidget {
  const _AddItems({required this.stage, required this.title});

  final String stage;
  final String title;

  @override
  State<_AddItems> createState() => _AddItemsState();
}

class _AddItemsState extends State<_AddItems> {
  final _lines = <ItemLine>[];

  @override
  Widget build(BuildContext context) {
    final entries = [for (final l in _lines) ?l.entry];
    return AlertDialog(
      key: const Key('add-items'),
      scrollable: true,
      title: Text(widget.title),
      content: SizedBox(
        width: 380,
        child: ItemLines(
          id: widget.stage,
          lines: _lines,
          onChanged: () => setState(() {}),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(S.cancel.t),
        ),
        FilledButton(
          key: const Key('add-items-ok'),
          onPressed: entries.isEmpty
              ? null
              : () => Navigator.of(context).pop(entries),
          child: Text(S.ok.t),
        ),
      ],
    );
  }
}
