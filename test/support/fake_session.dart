import 'package:anisched/src/models/document.dart';
import 'package:anisched/src/services/document_session.dart';

/// A document session for the screen alone: a named document, some recent
/// files, saved or not; counts its saves.
class FakeSession implements DocumentSessionBase {
  FakeSession({this.document, this.recents = const [], this.dirty = false});

  factory FakeSession.named(
    String name, {
    int recents = 0,
    bool dirty = false,
  }) {
    DocumentRef ref(String n) =>
        DocumentRef(location: '/docs/$n.anisched', name: '$n.anisched');
    return FakeSession(
      document: ref(name),
      dirty: dirty,
      recents: [
        for (var i = 1; i <= recents; i++)
          (
            ref: ref('$name $i'),
            openedAt: DateTime(2026, 11, i),
            needsReconnect: i == recents,
          ),
      ],
    );
  }

  @override
  final DocumentRef? document;
  @override
  final List<RecentDocument> recents;
  @override
  bool dirty;
  @override
  Object? lastSaveError;

  int saves = 0;

  @override
  Future<void> save({bool force = false}) async => saves++;

  @override
  Future<bool> needsReconnect(DocumentRef ref) async => false;

  @override
  bool hasLastWritten(DocumentRef ref) => false;

  @override
  Stream<DocumentChange> get changes => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
