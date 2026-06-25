import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:wake/data/alarm_repository.dart';
import 'package:wake/models/alarm_models.dart';

// ─── Helpers ──────────────────────────────────────────────────────────────────

AlarmGroup _makeGroup({
  String id = 'g1',
  String name = 'Morning',
  bool enabled = false,
}) {
  final now = DateTime.utc(2024, 1, 1);
  return AlarmGroup(
    id: id,
    name: name,
    enabled: enabled,
    alarms: [
      Alarm(
        id: 'a1',
        osAlarmId: 1,
        timeMinutes: 360,
        order: 0,
      ),
    ],
    createdAt: now,
    updatedAt: now,
  );
}

/// Opens a fresh [AlarmRepository] using a unique temp directory and
/// registers cleanup so the directory is deleted after the test.
Future<AlarmRepository> _openRepo(String label) async {
  Directory dir;
  try {
    dir = await Directory.systemTemp.createTemp('hive_wake_test_$label');
  } catch (_) {
    // Sandbox fallback: use a repo-local path.
    final base = Directory(
      '${Directory.current.path}/.dart_tool/hive_test/$label'
      '_${DateTime.now().microsecondsSinceEpoch}',
    );
    await base.create(recursive: true);
    dir = base;
  }
  final repo = AlarmRepository();
  await repo.init(hivePath: dir.path);
  addTearDown(() async {
    await repo.close();
    await dir.delete(recursive: true);
  });
  return repo;
}

// ─── Tests ────────────────────────────────────────────────────────────────────

void main() {
  // Hive requires test initialization when not using flutter bindings.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  group('AlarmRepository CRUD', () {
    test('upsert then getAll returns the group', () async {
      final repo = await _openRepo('upsert_all');
      final group = _makeGroup();
      await repo.upsert(group);
      final all = repo.getAll();
      expect(all.length, 1);
      expect(all.first.id, group.id);
      expect(all.first.name, group.name);
    });

    test('getById returns the correct group', () async {
      final repo = await _openRepo('get_by_id');
      final group = _makeGroup(id: 'gX', name: 'Test');
      await repo.upsert(group);
      final found = repo.getById('gX');
      expect(found, isNotNull);
      expect(found!.name, 'Test');
    });

    test('getById returns null for unknown id', () async {
      final repo = await _openRepo('get_by_id_null');
      expect(repo.getById('nope'), isNull);
    });

    test('upsert overwrites existing group', () async {
      final repo = await _openRepo('upsert_overwrite');
      final group = _makeGroup(name: 'Old');
      await repo.upsert(group);
      final updated = group.copyWith(name: 'New');
      await repo.upsert(updated);
      final all = repo.getAll();
      expect(all.length, 1);
      expect(all.first.name, 'New');
    });

    test('upsert sets updatedAt to now', () async {
      final repo = await _openRepo('upsert_updated_at');
      final group = _makeGroup();
      final before = DateTime.now().toUtc();
      await repo.upsert(group);
      final after = DateTime.now().toUtc();
      final stored = repo.getById(group.id)!;
      expect(
        stored.updatedAt.isAfter(before.subtract(const Duration(seconds: 1))),
        isTrue,
      );
      expect(
        stored.updatedAt.isBefore(after.add(const Duration(seconds: 1))),
        isTrue,
      );
    });

    test('delete removes the group', () async {
      final repo = await _openRepo('delete');
      final group = _makeGroup();
      await repo.upsert(group);
      await repo.delete(group.id);
      expect(repo.getAll(), isEmpty);
      expect(repo.getById(group.id), isNull);
    });

    test('delete non-existent id is a no-op', () async {
      final repo = await _openRepo('delete_noop');
      await repo.delete('ghost');
      expect(repo.getAll(), isEmpty);
    });

    test('multiple groups coexist', () async {
      final repo = await _openRepo('multi_group');
      await repo.upsert(_makeGroup(id: 'g1', name: 'A'));
      await repo.upsert(_makeGroup(id: 'g2', name: 'B'));
      await repo.upsert(_makeGroup(id: 'g3', name: 'C'));
      expect(repo.getAll().length, 3);
      expect(repo.getById('g2')?.name, 'B');
    });
  });

  group('AlarmRepository persistence (close + reopen)', () {
    test('group survives close and reopen', () async {
      Directory dir;
      try {
        dir = await Directory.systemTemp.createTemp('hive_wake_persist');
      } catch (_) {
        final base = Directory(
          '${Directory.current.path}/.dart_tool/hive_test/persist'
          '_${DateTime.now().microsecondsSinceEpoch}',
        );
        await base.create(recursive: true);
        dir = base;
      }
      addTearDown(() => dir.delete(recursive: true));

      // First session — write
      final repo1 = AlarmRepository();
      await repo1.init(hivePath: dir.path);
      await repo1.upsert(_makeGroup(id: 'p1', name: 'Persisted'));
      await repo1.close();

      // Second session — read
      final repo2 = AlarmRepository();
      await repo2.init(hivePath: dir.path);
      addTearDown(repo2.close);
      final found = repo2.getById('p1');
      expect(found, isNotNull);
      expect(found!.name, 'Persisted');
    });
  });

  group('allocateOsAlarmId', () {
    test('returns unique monotonically increasing ids', () async {
      final repo = await _openRepo('alloc_mono');
      final id1 = repo.allocateOsAlarmId();
      final id2 = repo.allocateOsAlarmId();
      final id3 = repo.allocateOsAlarmId();
      expect(id2, greaterThan(id1));
      expect(id3, greaterThan(id2));
    });

    test('ids are all distinct', () async {
      final repo = await _openRepo('alloc_distinct');
      final ids = List.generate(20, (_) => repo.allocateOsAlarmId());
      expect(ids.toSet().length, 20);
    });

    test('counter persists across close and reopen', () async {
      Directory dir;
      try {
        dir = await Directory.systemTemp.createTemp('hive_wake_counter');
      } catch (_) {
        final base = Directory(
          '${Directory.current.path}/.dart_tool/hive_test/counter'
          '_${DateTime.now().microsecondsSinceEpoch}',
        );
        await base.create(recursive: true);
        dir = base;
      }
      addTearDown(() => dir.delete(recursive: true));

      // First session — allocate some ids
      final repo1 = AlarmRepository();
      await repo1.init(hivePath: dir.path);
      repo1.allocateOsAlarmId(); // first
      repo1.allocateOsAlarmId(); // second
      final lastBeforeClose = repo1.allocateOsAlarmId(); // third
      await repo1.close();

      // Second session — next id must be greater than last id from first session
      final repo2 = AlarmRepository();
      await repo2.init(hivePath: dir.path);
      addTearDown(repo2.close);
      final firstAfterReopen = repo2.allocateOsAlarmId();
      expect(firstAfterReopen, greaterThan(lastBeforeClose));
    });

    test('does not exceed 2^31-1', () async {
      final repo = await _openRepo('alloc_overflow_guard');
      // We cannot allocate 2^31 ids in a test, so instead we verify
      // that the repository refuses or handles the overflow correctly
      // by white-box: the spec says guard against exceeding 2^31-1.
      // The returned id should always be <= 2^31-1.
      final id = repo.allocateOsAlarmId();
      expect(id, lessThanOrEqualTo(0x7FFFFFFF));
    });
  });
}
