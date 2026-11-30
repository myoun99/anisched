import 'package:flutter/material.dart';

import '../controllers/registration.dart';
import '../models/number_style.dart';
import 'cut_add_tools.dart';
import 'instant.dart';
import 'text/strings.dart';
import 'widgets.dart';

/// Asks which cuts to add to a unit with the register screen's tools
/// ([CutAddTools]: a range, or one by name), shown as they will be saved
/// and as the register screen shows them ([PlannedCutBlock], from
/// [preview] — the data's rule: a cut the episode has takes this card's
/// stage; only one that has it already is red). The range starts after
/// the episode's highest number ([taken]). Returns the cut names, or null
/// when cancelled.
Future<List<String>?> askNewCuts(
  BuildContext context, {
  required NumberStyle style,
  required Set<String> taken,
  required Map<String, CellPlan> Function(List<String> names) preview,
}) => showInstantDialog<List<String>>(
  context: context,
  builder: (_) => _AddCuts(style: style, taken: taken, preview: preview),
);

class _AddCuts extends StatefulWidget {
  const _AddCuts({
    required this.style,
    required this.taken,
    required this.preview,
  });

  final NumberStyle style;
  final Set<String> taken;
  final Map<String, CellPlan> Function(List<String> names) preview;

  @override
  State<_AddCuts> createState() => _AddCutsState();
}

class _AddCutsState extends State<_AddCuts> {
  late final _cuts = CutDraft(
    count: 0,
    prefix: widget.style.prefix,
    width: widget.style.digits,
  );

  /// The range starts after the episode's highest number in the style.
  int _next() {
    final run = RegExp('^${RegExp.escape(widget.style.prefix)}(\\d+)\$');
    var top = 0;
    for (final n in widget.taken) {
      final m = run.firstMatch(n);
      final v = m == null ? null : int.tryParse(m[1]!);
      if (v != null && v > top) top = v;
    }
    return top + 1;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final cells = _cuts.cells;
    final names = [for (final id in cells) _cuts.valueOf(id)];
    final plan = cells.isEmpty
        ? const <String, CellPlan>{}
        : widget.preview(names);
    final clashes = [
      for (final (i, id) in cells.indexed)
        if (plan[names[i]] is CellClash) id,
    ];
    return AlertDialog(
      key: const Key('add-cuts'),
      scrollable: true,
      title: DialogTitle(Icons.add_box_outlined, S.addX.f({'x': S.cutNoun.t})),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            CutAddTools(
              draft: _cuts,
              first: _next(),
              onChanged: () => setState(() {}),
            ),
            // What will be saved; a number already there in red.
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 140),
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final (i, id) in cells.indexed)
                      PlannedCutBlock(
                        key: Key('add-cell-$id'),
                        label: _cuts.shown(id),
                        plans: [plan[names[i]]],
                      ),
                  ],
                ),
              ),
            ),
            if (clashes.isNotEmpty)
              Text(
                S.cutsTaken.f({
                  'names': [for (final id in clashes) _cuts.shown(id)]
                      .join(', '),
                }),
                key: const Key('add-clash'),
                style: TextStyle(fontSize: 12, color: scheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(S.cancel.t),
        ),
        FilledButton(
          key: const Key('add-ok'),
          // Something to add besides the red ones (skipped, said after).
          onPressed: clashes.length < cells.length
              ? () => Navigator.of(context).pop(names)
              : null,
          child: Text(S.ok.t),
        ),
      ],
    );
  }
}
