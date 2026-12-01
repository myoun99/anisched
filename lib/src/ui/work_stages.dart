import 'dart:async';

import 'package:flutter/material.dart';

import '../models/catalogue.dart';
import '../services/catalogue_reader.dart';
import '../services/catalogue_store.dart';
import 'format.dart';
import 'instant.dart';
import 'name_lines.dart';
import 'notice.dart';
import 'text/strings.dart';
import 'theme.dart';

/// A work's own stage list, edited from its line in the work list (유저
/// 2026-12-01): renamed, put in order, added, taken out (archived — its
/// work stays), and each stage's kind — by cut, or a list of names.
/// The same line editor as the presets and the roles ([NameLines]).
Future<void> showWorkStages(
  BuildContext context, {
  required int workId,
  required String title,
  required CatalogueReader reader,
  required void Function(void Function(CatalogueStore store) write) write,
}) => showInstantDialog<void>(
  context: context,
  builder: (_) =>
      _WorkStages(workId: workId, title: title, reader: reader, write: write),
);

typedef _Stage = ({int id, String name, StageKind kind});

class _WorkStages extends StatefulWidget {
  const _WorkStages({
    required this.workId,
    required this.title,
    required this.reader,
    required this.write,
  });

  final int workId;
  final String title;
  final CatalogueReader reader;
  final void Function(void Function(CatalogueStore store) write) write;

  @override
  State<_WorkStages> createState() => _WorkStagesState();
}

class _WorkStagesState extends State<_WorkStages> {
  List<_Stage> _stages = const [];

  /// The stages that have work: ✕ hides them; the others it deletes.
  Set<int> _used = const {};
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  Future<void> _read() async {
    final n = ++_asked;
    final (stages, kinds, tasks) = await (
      widget.reader.stages(widget.workId),
      widget.reader.stageKinds(widget.workId),
      widget.reader.taskRows(
        workId: widget.workId,
        includeDone: true,
        includeHandedOff: true,
        includeArchived: true,
      ),
    ).wait;
    _used = {for (final t in tasks) t.stageId};
    if (!mounted || n != _asked) return;
    setState(
      () => _stages = [
        for (final s in stages)
          (
            id: s.id,
            name: s.name,
            kind: kinds[s.id] ?? defaultStageKind(s.name),
          ),
      ],
    );
  }

  /// The line whose name was just refused ([_change]).
  int? _refused;

  /// Drawn as [next] at once, written, and read again. A name the work
  /// already has (or an empty one) is refused: said under its [line],
  /// and the list read back as it is.
  void _change(
    List<_Stage> next,
    void Function(CatalogueStore store) write, {
    int? line,
  }) {
    final before = _stages;
    var refused = false;
    widget.write((store) {
      try {
        write(store);
      } on ArgumentError {
        refused = true;
      }
    });
    setState(() {
      _stages = refused ? before : next;
      _refused = refused ? line : null;
    });
    unawaited(_read());
  }

  /// Taken out: deleted when it never had work; otherwise hidden
  /// (archived, its work kept) — and said so.
  void _remove(List<_Stage> stages, int i) {
    final s = stages[i];
    var hidden = false;
    _change([...stages]..removeAt(i), (store) {
      try {
        store.deleteStage(s.id);
      } on StateError {
        hidden = true;
        store.archive(ArchiveKind.stage, s.id);
      }
    });
    if (hidden) {
      showNotice(
        context,
        S.stageHidden.t,
        key: const Key('stage-hidden'),
        icon: Icons.visibility_off_outlined,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final stages = _stages;
    // A plain dialog: an AlertDialog sizes itself by its content's
    // intrinsic width, which a list that can be dragged cannot give.
    return Dialog(
      key: const Key('work-stages'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                widget.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(right: 8),
                  child: NameLines(
                    id: 'work-${widget.workId}',
                    count: stages.length,
                    nameAt: (i) => stages[i].name,
                    nameShown: stageText,
                    renameOnLeave: true,
                    error: switch (_refused) {
                      final at? => (line: at, text: S.nameTaken.t),
                      null => null,
                    },
                    onRename: (i, name) {
                      final s = stages[i];
                      _change(
                        [...stages]..[i] = (id: s.id, name: name, kind: s.kind),
                        (store) => store.renameStage(s.id, name),
                        line: i,
                      );
                    },
                    onAdd: (name) => _change(
                      [
                        ...stages,
                        (id: -1, name: name, kind: defaultStageKind(name)),
                      ],
                      (store) => store.addStage(widget.workId, name),
                      line: stages.length,
                    ),
                    onRemove: (i) => _remove(stages, i),
                    dropTip: (i) => _used.contains(stages[i].id)
                        ? S.hideStage.t
                        : S.deleteForGood.t,
                    onMove: (from, to) {
                      final next = [...stages];
                      next.insert(to, next.removeAt(from));
                      _change(
                        next,
                        (store) => store.reorderStages(widget.workId, [
                          for (final s in next) s.id,
                        ]),
                      );
                    },
                    tools: (i) {
                      final s = stages[i];
                      final items = s.kind == StageKind.item;
                      return [
                        IconButton(
                          key: Key('work-stage-kind-${s.id}'),
                          tooltip: items ? S.kindItem.t : S.kindCut.t,
                          visualDensity: VisualDensity.compact,
                          onPressed: s.id < 0
                              ? null
                              : () {
                                  final kind = items
                                      ? StageKind.cut
                                      : StageKind.item;
                                  _change(
                                    [...stages]
                                      ..[i] = (
                                        id: s.id,
                                        name: s.name,
                                        kind: kind,
                                      ),
                                    (store) => store.setStageKind(s.id, kind),
                                  );
                                },
                          icon: Icon(
                            items ? Icons.list_alt : Icons.movie_outlined,
                            size: 18,
                            color: c.muted,
                          ),
                        ),
                      ];
                    },
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const Key('work-stages-done'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(S.ok.t),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
