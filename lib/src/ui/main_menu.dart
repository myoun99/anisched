import 'dart:async';

import 'package:flutter/material.dart';

import '../services/device_settings.dart';
import '../models/document.dart';
import 'app_window.dart';
import 'document_menu.dart';
import 'text/strings.dart';
import 'theme.dart';
import 'undo.dart';

/// A line of the main menu: where the app goes when it is pressed.
typedef MenuPlace = ({String key, IconData icon, String word, VoidCallback go});

/// The main menu: the document's name over its file buttons and the
/// recent files, then the [places] with no tab of their own. Every press
/// closes the window first; what it runs opens over [context].
Future<void> showMainMenu(
  BuildContext context, {
  required DocumentMenu? file,
  required List<MenuPlace> places,
}) {
  // Each recent row asked afresh whether it can still be reached (a cheap
  // look, no read); the session's change redraws the flag.
  for (final r in file?.recents ?? const <RecentDocument>[]) {
    unawaited(file!.session.needsReconnect(r.ref));
  }
  return showAppWindow<void>(
    context,
    key: const Key('main-menu'),
    title: file == null
        ? S.menu.t
        : DocumentMenu.displayName(file.session.document),
    builder: (window) {
      void run(VoidCallback go) {
        Navigator.of(window).pop();
        go();
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (file != null)
            StreamBuilder<void>(
              stream: file.session.changes,
              builder: (_, _) => _FilePart(
                file: file,
                run: (job) => run(() => unawaited(job(context))),
              ),
            ),
          for (final p in places)
            _MenuRow(
              key: Key('menu-${p.key}'),
              icon: p.icon,
              word: p.word,
              onTap: () => run(p.go),
            ),
        ],
      );
    },
  );
}

class _FilePart extends StatelessWidget {
  const _FilePart({required this.file, required this.run});

  final DocumentMenu file;
  final void Function(Future<void> Function(BuildContext context) job) run;

  @override
  Widget build(BuildContext context) {
    final browser = file.browser;
    final buttons = [
      if (!browser)
        (
          'file-save',
          Icons.save_outlined,
          S.fileSave.t,
          file.saveNow,
          ShortcutAction.fileSave,
        ),
      (
        'file-open',
        browser ? Icons.upload_file_outlined : Icons.folder_open_outlined,
        browser ? S.fileImport.t : S.fileOpen.t,
        file.open,
        ShortcutAction.fileOpen,
      ),
      (
        'file-new',
        Icons.note_add_outlined,
        S.fileNew.t,
        file.newDocument,
        ShortcutAction.fileNew,
      ),
      (
        'file-save-as',
        browser ? Icons.download_outlined : Icons.save_as_outlined,
        browser ? S.fileExport.t : S.fileSaveAs.t,
        file.saveAs,
        ShortcutAction.fileSaveAs,
      ),
    ];
    final recents = file.recents;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 8,
          children: [
            for (final (key, icon, word, job, action) in buttons)
              Expanded(
                child: _FileButton(
                  key: Key(key),
                  icon: icon,
                  word: word,
                  keys: shortcutKeys.value[action]?.firstOrNull,
                  onTap: () => run(job),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (recents.isNotEmpty) ...[
          _MenuHead(S.recentFiles.t, key: const Key('file-recent')),
          for (final (i, r) in recents.indexed)
            _MenuRow(
              key: Key('file-recent-$i'),
              icon: r.needsReconnect
                  ? Icons.link_off
                  : Icons.description_outlined,
              word: DocumentMenu.displayName(r.ref),
              note: r.needsReconnect ? S.reconnect.t : null,
              onTap: () => run((context) => file.openRecent(context, r)),
            ),
          const Divider(height: 13),
        ],
      ],
    );
  }
}

class _FileButton extends StatelessWidget {
  const _FileButton({
    super.key,
    required this.icon,
    required this.word,
    required this.onTap,
    this.keys,
  });

  final IconData icon;
  final String word;
  final VoidCallback onTap;

  /// Its keys, the tooltip.
  final String? keys;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Tooltip(
      message: [word, ?keys].join('  '),
      child: Material(
        color: c.panelAlt,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: c.line),
          borderRadius: BorderRadius.circular(12),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 70,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 5,
                children: [
                  Icon(icon, size: 22),
                  // Two lines hold the longest (「다른 이름으로 저장」).
                  Text(
                    word,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11.5, height: 1.15),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuHead extends StatelessWidget {
  const _MenuHead(this.word, {super.key});

  final String word;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
    child: Text(
      word,
      style: TextStyle(fontSize: 12, color: AppColors.of(context).muted),
    ),
  );
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    super.key,
    required this.icon,
    required this.word,
    required this.onTap,
    this.note,
  });

  final IconData icon;
  final String word;
  final String? note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
        child: Row(
          spacing: 12,
          children: [
            Icon(icon, size: 20, color: c.muted),
            Expanded(
              child: Text(word, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            if (note case final n?)
              Text('— $n', style: TextStyle(fontSize: 12, color: c.muted)),
          ],
        ),
      ),
    );
  }
}
