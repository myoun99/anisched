import 'package:anisched/src/services/catalogue_store.dart';
import 'package:anisched/src/services/database.dart';
import 'package:anisched/src/services/device_settings.dart';
import 'package:anisched/src/services/sample_data.dart';

/// The app's example catalogue ([fillSample]) in an in-memory database
/// whose clock is [now]. Without the example's timer records and day off
/// unless [timer] — most tests record their own time. In Korean unless
/// [lang] (the tests read Korean).
CatalogueStore sampleCatalogue(
  DateTime now, {
  bool timer = false,
  LanguageChoice lang = LanguageChoice.ko,
}) {
  final store = CatalogueStore(openAppDatabase(':memory:'), clock: () => now);
  fillSample(store, now, lang: lang, timer: timer);
  return store;
}
