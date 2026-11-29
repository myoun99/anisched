import 'package:file_selector/file_selector.dart';

import '../models/document.dart';

/// What the open dialogs show, on every platform: **any file** (유저
/// 2026-11-29: 「전 플랫폼 피커는 Anicel 참고해서」 — after a `.anisched` in
/// Google Drive could not be picked on an iPhone).
///
/// A provider such as Google Drive does not know our own type, so a filter
/// on it greys the very file out; a file saved without its extension would
/// be hidden by an extension filter too. The picker lets anything through
/// and the open reads the content (`NotADocumentException` says what a
/// wrong file is). The runners follow the same rule: iOS opens for
/// `public.data`, Android for `*/*`, macOS without a type filter.
const List<XTypeGroup> openDocumentTypes = [];

/// What Save As writes: the document type, so a new file gets its
/// extension and its icon.
const XTypeGroup saveDocumentType = XTypeGroup(
  label: 'Anisched',
  extensions: [documentExtension],
  uniformTypeIdentifiers: ['com.myoun.anisched.document'],
);
