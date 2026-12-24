import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../services/catalogue_reader.dart';
import '../services/catalogue_store.dart';
import '../services/document_session.dart';
import '../services/work_timer.dart';
import 'shell.dart';
import 'text/strings.dart';
import 'theme.dart';

/// The device's letters are followed up to this: the rows of the frame, the
/// charts and the lists are as high as they are, and hold letters no
/// larger (frame_layout_test walks every screen with them).
const largestLetters = 1.3;

class AnischedApp extends StatefulWidget {
  const AnischedApp({
    super.key,
    this.reader,
    this.store,
    this.timer,
    this.session,
    this.remote,
    this.deviceId,
    this.onSample,
  });

  /// Reads the user's catalogue; null shows empty views (widget tests).
  final CatalogueReader? reader;

  /// Writes (status changes); null keeps the app read-only.
  final CatalogueStore? store;

  /// The work timer's store.
  final WorkTimerStore? timer;

  /// The open document; null hides the file menu.
  final DocumentSessionBase? session;

  /// The last resume check.
  final ValueListenable<RemoteCheck?>? remote;

  /// This device in the document's devices list ([AppShell.deviceId]).
  final String? deviceId;

  /// Offered on an empty document (the web preview); see [AppShell].
  final void Function(CatalogueStore store, DateTime now)? onSample;

  @override
  State<AnischedApp> createState() => _AnischedAppState();
}

class _AnischedAppState extends State<AnischedApp> with WidgetsBindingObserver {
  final _settings = Listenable.merge([themeModeSetting, appLang]);

  @override
  void initState() {
    super.initState();
    appLang.addListener(_relabel);
    languageSetting.addListener(_resolve);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    languageSetting.removeListener(_resolve);
    appLang.removeListener(_relabel);
    super.dispose();
  }

  void _resolve() => appLang.value = resolveLang(
    languageSetting.value,
    WidgetsBinding.instance.platformDispatcher.locales,
  );

  /// The device language changed: follow it unless one is fixed.
  @override
  void didChangeLocales(List<Locale>? locales) => _resolve();

  /// Words are read in build methods, some of them under const widgets:
  /// on a language change every element builds again (state is kept).
  void _relabel() {
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    (context as Element).visitChildren(mark);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _settings,
      builder: (context, _) => MaterialApp(
        themeMode: themeModeSetting.value,
        themeAnimationDuration: Duration.zero,
        title: 'Anisched',
        debugShowCheckedModeBanner: false,
        locale: appLang.value.locale,
        supportedLocales: [for (final l in Lang.values) l.locale],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: AppTheme.light(appLang.value),
        darkTheme: AppTheme.dark(appLang.value),
        scrollBehavior: const AlwaysScrollbarBehavior(),
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          maxScaleFactor: largestLetters,
          child: child!,
        ),
        home: AppShell(
          // The app opens on the dashboard (유저 2026-11-28).
          initialView: AppView.dashboard,
          reader: widget.reader,
          store: widget.store,
          timer: widget.timer,
          session: widget.session,
          remote: widget.remote,
          deviceId: widget.deviceId,
          onSample: widget.onSample,
        ),
      ),
    );
  }
}
