import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/platform/document_types.dart';
import 'package:flutter_test/flutter_test.dart';

/// 유저 2026-11-29 (iPhone, Google Drive): the open dialogs filter on
/// nothing, as Anicel's do; Save As still names the document type.
void main() {
  test('opening shows any file; saving writes the document type', () {
    expect(openDocumentTypes, isEmpty);
    expect(saveDocumentType.extensions, [documentExtension]);
    expect(saveDocumentType.uniformTypeIdentifiers, [
      'com.myoun.anisched.document',
    ]);
  });
}
