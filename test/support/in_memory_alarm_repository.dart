/// Shared test double: an in-memory [AlarmRepository] for widget/state tests.
///
/// **Why this exists.** Real Hive `Box.put()` dispatches native file I/O to the
/// Dart event loop. Inside `testWidgets`' fakeAsync zone, that completer never
/// resolves (the real loop doesn't run during `pump()`), so any test that
/// persists through Hive — or tears down a Hive box — hangs until the test
/// timeout (observed: ~10 minutes). Use THIS in any test that pumps widgets or
/// drives a controller that writes; only use a real temp-dir Hive repo in the
/// repository's own unit tests where persistence itself is under test.
library;

import 'package:wake/data/alarm_repository.dart';
import 'package:wake/models/alarm_models.dart';

class InMemoryAlarmRepository implements AlarmRepository {
  final Map<String, AlarmGroup> _groups = {};
  int _counter = 0;

  @override
  Future<void> init({String? hivePath}) async {}

  @override
  Future<void> close() async {}

  @override
  List<AlarmGroup> getAll() => _groups.values.toList(growable: false);

  @override
  AlarmGroup? getById(String id) => _groups[id];

  @override
  Future<void> upsert(AlarmGroup group) async {
    // Mirror the real repo: stamp updatedAt on write.
    _groups[group.id] = group.copyWith(updatedAt: DateTime.now().toUtc());
  }

  @override
  Future<void> delete(String id) async {
    _groups.remove(id);
  }

  @override
  int allocateOsAlarmId() => ++_counter;

  bool _onboarded = false;

  @override
  bool isOnboarded() => _onboarded;

  @override
  Future<void> setOnboarded() async {
    _onboarded = true;
  }
}
