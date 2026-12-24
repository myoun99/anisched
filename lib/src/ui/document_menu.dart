import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable, kIsWeb;
import 'package:flutter/material.dart';

import '../models/document.dart';
import '../platform/documents.dart';
import '../services/document_session.dart';
import 'document_trouble.dart';
import 'frame.dart';
import 'pick_field.dart';
import 'notice.dart';
import 'theme.dart';
import 'text/strings.dart';

/// Where the user picks a document to open, and where Save As puts it.
abstract interface class DocumentPicker {
  Future<DocumentRef?> pickOpen(BuildContext context);

  /// Saves [session]'s document under a new place; false if backed out.
  Future<bool> saveAs(
    BuildContext context,
    DocumentSessionBase session,
    String suggestedName,
  );
}

/// The platform's own pickers (file dialogs on desktop, the document
/// picker on iOS and macOS, SAF on Android).
class PlatformPicker implements DocumentPicker {
  const PlatformPicker();

  @override
  Future<DocumentRef?> pickOpen(BuildContext context) => pickDocument();

  @override
  Future<bool> saveAs(
    BuildContext context,
    DocumentSessionBase session,
    String suggestedName,
  ) => session.saveAsPlaced(placeNewDocument, name: suggestedName);
}

/// Test stand-in: a typed file path.
class PathPromptPicker implements DocumentPicker {
  const PathPromptPicker();

  static DocumentRef? _ref(String? path) {
    final p = path?.trim() ?? '';
    if (p.isEmpty) return null;
    final full = p.endsWith('.anisched') ? p : '$p.anisched';
    final name = full.split(RegExp(r'[/\\]')).last;
    return DocumentRef(location: full, name: name);
  }

  @override
  Future<DocumentRef?> pickOpen(BuildContext context) async =>
      _ref(await askName(context, title: S.fileOpen.t));

  @override
  Future<bool> saveAs(
    BuildContext context,
    DocumentSessionBase session,
    String suggestedName,
  ) async {
    final ref = _ref(
      await askName(context, title: S.fileSave.t, initial: suggestedName),
    );
    if (ref == null) return false;
    await session.saveAs(ref);
    return true;
  }
}

/// A name typed for Save As, as the file is to be called (before its
/// extension): trimmed, a typed 「.anisched」 taken off.
String saveAsName(String typed) => documentDisplayName(typed.trim()).trim();

/// What can be done with the document's file (Anicel's file menu): 새로 ·
/// 열기 · 저장 · 다른 이름으로 저장 and the recent files — the one place each
/// is done, for the head's save button, the main menu and the keys.
class DocumentMenu {
  const DocumentMenu({
    required this.session,
    required this.picker,
    this.browser = kIsWeb,
  });

  /// In a browser the document lives in the page: saving is exporting a
  /// file, opening is bringing one in (the words say so).
  final bool browser;

  final DocumentSessionBase session;
  final DocumentPicker picker;

  static String displayName(DocumentRef? ref) =>
      ref == null ? S.untitled.t : documentDisplayName(ref.name);

  /// Runs [job]; a failure shows its dialog, which can try again or put
  /// [ref] back from this device's last save.
  /// True when [job] went through.
  Future<bool> _run(
    BuildContext context,
    Future<void> Function() job, {
    DocumentRef? ref,
  }) async {
    try {
      await job();
      return true;
    } on Object catch (e) {
      if (!context.mounted) return false;
      await showDocumentTrouble(
        context,
        e,
        retry: () => _run(context, job, ref: ref),
        // Offered only when this device holds a copy to put back.
        restore: ref == null || !session.hasLastWritten(ref)
            ? null
            : () => session.restoreLastWritten(ref),
      );
      return false;
    }
  }

  /// 「새로」: a new untitled document.
  Future<void> newDocument(BuildContext context) =>
      _run(context, session.startUntitled);

  /// 「저장」: the document now, whether or not anything changed (the
  /// button to be sure it is written); an untitled one asks where, as
  /// 「다른 이름으로 저장」. A short 「저장함」 after.
  Future<void> saveNow(BuildContext context) async {
    if (session.document == null) return saveAs(context);
    final ok = await _run(
      context,
      () => session.save(force: true),
      ref: session.document,
    );
    if (ok && context.mounted) {
      showNotice(
        context,
        S.savedNow.t,
        key: const Key('file-saved'),
        icon: Icons.check_circle_outline,
      );
    }
  }

  /// 「다른 이름으로 저장」: the name first, in the app's own small window
  /// (the name alone; 「.anisched」 shown faint, never typed), then the
  /// platform's place.
  Future<void> saveAs(BuildContext context) async {
    final typed = await askName(
      context,
      title: S.fileSave.t,
      initial: displayName(session.document),
      suffix: '.$documentExtension',
      icon: Icons.save_as_outlined,
    );
    final name = typed == null ? '' : saveAsName(typed);
    if (name.isEmpty || !context.mounted) return;
    await _run(
      context,
      () => picker.saveAs(context, session, withDocumentExtension(name)),
    );
  }

  /// 「열기」: [known] (a recent file) or one the platform picks.
  Future<void> open(BuildContext context, [DocumentRef? known]) async {
    final ref = known ?? await picker.pickOpen(context);
    if (ref == null || !context.mounted) return;
    await _run(context, () => session.openDocument(ref), ref: ref);
  }

  /// A recent file; one marked to reconnect is tried once, and if it
  /// still cannot be reached the platform's picker asks for it again
  /// (as in Anicel).
  Future<void> openRecent(BuildContext context, RecentDocument r) async {
    if (!r.needsReconnect) return open(context, r.ref);
    try {
      await session.openDocument(r.ref);
    } on Object {
      if (context.mounted) await open(context);
    }
  }

  /// The save button and its key: 저장, or in a browser the export.
  Future<void> save(BuildContext context) =>
      browser ? saveAs(context) : saveNow(context);

  /// The recent files but the open one.
  List<RecentDocument> get recents => [
    for (final r in session.recents)
      if (r.ref.location != session.document?.location) r,
  ];
}

/// The head's 저장 (유저 2026-12-24: 「저장버튼이 보여야 직관적」): a press
/// saves now. A dot while something waits to be saved, or the file has no
/// place yet; the state's own icon in red when it could not be ([SaveState])
/// — pressed then, the error's window, which tries again.
class SaveButton extends StatelessWidget {
  const SaveButton({super.key, required this.menu, this.remote});

  final DocumentMenu menu;

  /// The last resume check; set again by the error window's 「다시 시도」.
  final ValueListenable<RemoteCheck?>? remote;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<RemoteCheck?>(
    valueListenable: remote ?? const AlwaysStoppedAnimation(null),
    builder: (context, check, _) {
      final session = menu.session;
      final st = SaveState.of(context, session, check);
      final waits = session.dirty || session.document == null;
      return HeadButton(
        key: const Key('save'),
        icon: st.trouble ? st.icon : Icons.save_outlined,
        color: st.trouble ? st.color : null,
        word: '${S.fileSave.t} · ${st.detail ?? st.word}',
        dot: waits && !st.trouble,
        onTap: () => st.error == null
            ? unawaited(menu.save(context))
            : unawaited(
                st.show(context, session, SaveState.recheckOf(session, remote)),
              ),
      );
    },
  );
}

/// Where the document stands, as one icon and one word (and the error,
/// when there is one: one line in the user's language, the whole of it in
/// [show]).
class SaveState {
  const SaveState(
    this.icon,
    this.color,
    this.word, [
    this.error,
    this.fromSave = false,
    this.trouble = false,
  ]);

  /// Not merely unsaved: the file could not be written or read.
  final bool trouble;

  final IconData icon;
  final Color color;
  final String word;
  final Object? error;

  /// The error came from saving (trying again saves).
  final bool fromSave;

  String? get detail => switch (error) {
    final e? => DocumentTrouble.of(e).kind.text,
    null => null,
  };

  /// The error's dialog; 「다시 시도」 saves again, or checks the file
  /// again through [recheck].
  Future<void> show(
    BuildContext context,
    DocumentSessionBase session,
    Future<void> Function()? recheck,
  ) => showDocumentTrouble(
    context,
    error!,
    retry: fromSave ? session.save : recheck,
    restore: switch (session.document) {
      final ref? when session.hasLastWritten(ref) =>
        () => session.restoreLastWritten(ref),
      _ => null,
    },
  );

  /// Checks the document again and hands the answer to [remote] (when it
  /// can be set).
  static Future<void> Function()? recheckOf(
    DocumentSessionBase session,
    ValueListenable<RemoteCheck?>? remote,
  ) => switch (remote) {
    final ValueNotifier<RemoteCheck?> n =>
      () async => n.value = await session.resume(),
    _ => null,
  };

  static SaveState of(
    BuildContext context,
    DocumentSessionBase session,
    RemoteCheck? remote,
  ) {
    final c = AppColors.of(context);
    final red = Theme.of(context).colorScheme.error;
    final err = session.lastSaveError;
    return switch (remote) {
      _ when err != null => SaveState(
        Icons.error_outline,
        red,
        S.notSaved.t,
        err,
        true,
        true,
      ),
      RemoteMissing() => SaveState(
        Icons.error_outline,
        red,
        S.fileMissing.t,
        null,
        false,
        true,
      ),
      RemoteUnreachable(:final error) => SaveState(
        Icons.cloud_off,
        red,
        S.notSaved.t,
        error,
        false,
        true,
      ),
      _ when session.document == null => SaveState(
        Icons.cloud_off,
        c.faint,
        S.notSaved.t,
      ),
      _ when session.dirty => SaveState(
        Icons.cloud_upload_outlined,
        c.muted,
        S.saving.t,
      ),
      // The last check merged another device's changes in and saved
      // them (유저 2026-12-02).
      RemoteMerged() => SaveState(
        Icons.cloud_sync_outlined,
        c.muted,
        S.docMerged.t,
      ),
      _ => SaveState(Icons.cloud_done_outlined, c.muted, S.saved.t),
    };
  }
}

/// A file menu line: an icon, then its word.
