import 'dart:convert';
import 'dart:io';

import '../models/document.dart';
import 'document_codec.dart';

/// The copy of the last write (유저 2026-11-28: a document at 0 bytes).
///
/// Before a document is replaced, the bytes about to go out are kept in
/// [folder] with what they are (size, hash) and whether the write
/// finished. A write cut short — the app killed while the provider had the
/// file open, cut to nothing — is then put right from this copy at the
/// next start or return (`DocumentSession.resume`), or on request
/// (`restoreLastWritten`). Only this device's own last write is ever put
/// back, and only over an empty file or one this device was writing.
class LastWritten {
  const LastWritten(this.folder);

  final String folder;

  /// Where [location]'s copy lives, without extension: an FNV-1a hash of
  /// the location names it (the location itself is kept in the notes).
  String _base(String location) {
    var h = 0x811c9dc5;
    for (final b in utf8.encode(location)) {
      h = ((h ^ b) * 0x01000193) & 0xffffffff;
    }
    final name = h.toRadixString(16).padLeft(8, '0');
    return '$folder${Platform.pathSeparator}$name';
  }

  /// [location]'s copy: its file, what it is, and whether the write of it
  /// has not been seen to finish. Null when none is kept.
  ({String path, int size, int hash, bool pending})? of(String location) {
    final base = _base(location);
    final path = '$base.$documentExtension';
    final notes = File('$base.json');
    if (!notes.existsSync() || !File(path).existsSync()) return null;
    try {
      final json = jsonDecode(notes.readAsStringSync());
      if (json
          case {
            'location': final String at,
            'size': final int size,
            'hash': final int hash,
            'pending': final bool pending,
          }
          when at == location) {
        return (path: path, size: size, hash: hash, pending: pending);
      }
    } on FormatException {
      // Unreadable notes: no copy.
    }
    return null;
  }

  /// Keeps [staged] as [location]'s copy, marked as being written.
  void keep(String staged, String location, DocumentContent content) {
    Directory(folder).createSync(recursive: true);
    final path = '${_base(location)}.$documentExtension';
    File(staged).copySync('$path.tmp');
    File('$path.tmp').renameSync(path);
    note(location, content, pending: true);
  }

  /// Notes what [location]'s copy is, and whether its write is [pending].
  void note(String location, DocumentContent content, {required bool pending}) {
    final path = '${_base(location)}.json';
    File('$path.tmp')
      ..writeAsStringSync(
        jsonEncode({
          'location': location,
          'size': content.size,
          'hash': content.hash,
          'pending': pending,
        }),
        flush: true,
      )
      ..renameSync(path);
  }
}
