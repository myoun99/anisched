import 'dart:io';

import 'package:flutter/services.dart';

/// The app's own fonts, for tests that measure words (the test font's
/// letters are all squares, far wider than real ones).
Future<void> loadAppFonts() async {
  Future<void> family(String name, List<String> files) async {
    final loader = FontLoader(name);
    for (final f in files) {
      final bytes = File(f).readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  await family('BIZUDPGothic', [
    'assets/fonts/BIZUDPGothic-Regular.ttf',
    'assets/fonts/BIZUDPGothic-Bold.ttf',
  ]);
  await family('NanumGothic', [
    'assets/fonts/NanumGothic-Regular.ttf',
    'assets/fonts/NanumGothic-Bold.ttf',
  ]);
  await family('NotoSansSC', [
    'assets/fonts/NotoSansSC-Regular.otf',
    'assets/fonts/NotoSansSC-Bold.otf',
  ]);
}
