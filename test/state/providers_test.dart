/// Unit tests for the Riverpod state foundation (lib/state/).
///
/// Uses a real [AlarmRepository] against a temp Hive directory and a
/// [FakeAlarmScheduler] so no OS/platform APIs are touched.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/data/alarm_repository.dart';
import 'package:wake/data/config_io.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/exact_alarm_permission.dart';
import 'package:wake/services/fake_alarm_scheduler.dart';
import 'package:wake/state/alarm_repository_provider.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/state/clock_provider.dart';
import 'package:wake/state/group_list_provider.dart';
import 'package:wake/state/next_alarm_provider.dart';

import '../support/in_memory_alarm_repository.dart';

// ─── Helpers ──────────────────────────────────────────────────────────────────

/// Opens a fresh [AlarmRepository] against a unique temp directory and
/// registers teardown cleanup.
Future<AlarmRepository> _openRepo(String label) async {
  Directory dir;
  try {
    dir = await Directory.systemTemp.createTemp('hive_state_test_$label');
  } catch (_) {
    final base = Directory(
      '${Directory.current.path}/.dart_tool/hive_test/state_$label'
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

/// Creates a [ProviderContainer] with the mandatory repository and scheduler
/// overrides. Registers teardown disposal.
ProviderContainer _makeContainer({
  required AlarmRepository repo,
  required FakeAlarmScheduler scheduler,
}) {
  final container = ProviderContainer(
    overrides: [
      alarmRepositoryProvider.overrideWith((ref) async => repo),
      alarmSchedulerProvider.overrideWith((ref) => scheduler),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Variant for [nextAlarmProvider] tests that also inject clock and location.
ProviderContainer _makeContainerWithClock({
  required AlarmRepository repo,
  required FakeAlarmScheduler scheduler,
  required DateTime fixedNow,
  required tz.Location location,
}) {
  final container = ProviderContainer(
    overrides: [
      alarmRepositoryProvider.overrideWith((ref) async => repo),
      alarmSchedulerProvider.overrideWith((ref) => scheduler),
      clockProvider.overrideWith((ref) => () => fixedNow),
      timezoneLocationProvider.overrideWith((ref) => () => location),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

AlarmGroup _makeGroup({
  String id = 'g1',
  String name = 'Morning',
  bool enabled = false,
  int timeMinutes = 360, // 06:00
  String alarmId = 'a1',
  String? label,
}) {
  final now = DateTime.utc(2026, 1, 1);
  return AlarmGroup(
    id: id,
    name: name,
    enabled: enabled,
    alarms: [
      Alarm(
        id: alarmId,
        osAlarmId: 0, // addGroup allocates real ids
        timeMinutes: timeMinutes,
        label: label,
        order: 0,
      ),
    ],
    createdAt: now,
    updatedAt: now,
  );
}

// ─── Tests ────────────────────────────────────────────────────────────────────

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tzdata.initializeTimeZones();
  });

  // ─── groupListProvider ────────────────────────────────────────────────────

  group('groupListProvider', () {
    test('initial load returns empty list when repo is empty', () async {
      final repo = await _openRepo('load_empty');
      final scheduler = FakeAlarmScheduler();
      final container = _makeContainer(repo: repo, scheduler: scheduler);

      final groups = await container.read(groupListProvider.future);
      expect(groups, isEmpty);
    });

    test('initial load returns groups already in the repo', () async {
      final repo = await _openRepo('load_existing');
      final now = DateTime.utc(2026, 1, 1);
      final existing = AlarmGroup(
        id: 'pre',
        name: 'Pre-existing',
        enabled: false,
        alarms: [
          Alarm(id: 'a1', osAlarmId: 99, timeMinutes: 360, order: 0),
        ],
        createdAt: now,
        updatedAt: now,
      );
      await repo.upsert(existing);

      final scheduler = FakeAlarmScheduler();
      final container = _makeContainer(repo: repo, scheduler: scheduler);

      final groups = await container.read(groupListProvider.future);
      expect(groups.length, 1);
      expect(groups.first.id, 'pre');
    });

    // ─── addGroup ───────────────────────────────────────────────────────────

    test('addGroup persists and list refreshes with the new group', () async {
      final repo = await _openRepo('add_group');
      final scheduler = FakeAlarmScheduler();
      final container = _makeContainer(repo: repo, scheduler: scheduler);
      await container.read(groupListProvider.future); // ensure initial build

      await container.read(groupListProvider.notifier).addGroup(
            _makeGroup(id: 'g1', name: 'Morning'),
          );

      final groups = await container.read(groupListProvider.future);
      expect(groups.length, 1);
      expect(groups.first.name, 'Morning');
    });

    test('addGroup allocates non-zero osAlarmIds for all alarms', () async {
      final repo = await _openRepo('add_alloc_ids');
      final scheduler = FakeAlarmScheduler();
      final container = _makeContainer(repo: repo, scheduler: scheduler);
      await container.read(groupListProvider.future); // ensure initial build

      final group = _makeGroup(id: 'g1');
      await container.read(groupListProvider.notifier).addGroup(group);

      final groups = await container.read(groupListProvider.future);
      final ids = groups.first.alarms.map((a) => a.osAlarmId).toList();
      expect(ids.every((id) => id > 0), isTrue,
          reason: 'all osAlarmIds must be > 0 after addGroup');
    });

    test('addGroup ids are stable across provider reloads', () async {
      final repo = await _openRepo('add_stable_ids');
      final scheduler = FakeAlarmScheduler();
      final container = _makeContainer(repo: repo, scheduler: scheduler);
      await container.read(groupListProvider.future); // ensure initial build

      await container.read(groupListProvider.notifier).addGroup(
            _makeGroup(id: 'g1'),
          );
      final firstRead = await container.read(groupListProvider.future);
      final idAfterAdd = firstRead.first.alarms.first.osAlarmId;

      container.invalidate(groupListProvider);
      final secondRead = await container.read(groupListProvider.future);
      final idAfterReload = secondRead.first.alarms.first.osAlarmId;

      expect(idAfterReload, idAfterAdd,
          reason: 'osAlarmId must be stable across reloads');
    });

    // ─── updateGroup ────────────────────────────────────────────────────────

    test('updateGroup persists and list refreshes with the update', () async {
      final repo = await _openRepo('update_group');
      final scheduler = FakeAlarmScheduler();
      final container = _makeContainer(repo: repo, scheduler: scheduler);
      await container.read(groupListProvider.future); // ensure initial build

      await container.read(groupListProvider.notifier).addGroup(
            _makeGroup(id: 'g1', name: 'Old name'),
          );

      final addedGroups = await container.read(groupListProvider.future);
      final added = addedGroups.first;

      await container.read(groupListProvider.notifier).updateGroup(
            added.copyWith(name: 'New name'),
          );

      final groups = await container.read(groupListProvider.future);
      expect(groups.first.name, 'New name');
    });

    // ─── deleteGroup ────────────────────────────────────────────────────────

    test('deleteGroup removes the group and list refreshes', () async {
      final repo = await _openRepo('delete_group');
      final scheduler = FakeAlarmScheduler();
      final container = _makeContainer(repo: repo, scheduler: scheduler);
      await container.read(groupListProvider.future); // ensure initial build

      await container.read(groupListProvider.notifier).addGroup(
            _makeGroup(id: 'g1'),
          );
      await container.read(groupListProvider.future); // load with added group

      await container.read(groupListProvider.notifier).deleteGroup('g1');

      final groups = await container.read(groupListProvider.future);
      expect(groups, isEmpty);
    });

    test('deleteGroup on unknown id is a no-op', () async {
      final repo = await _openRepo('delete_noop');
      final scheduler = FakeAlarmScheduler();
      final container = _makeContainer(repo: repo, scheduler: scheduler);
      await container.read(groupListProvider.future); // ensure initial build

      await container.read(groupListProvider.notifier).addGroup(
            _makeGroup(id: 'g1'),
          );
      await container.read(groupListProvider.future); // load with added group
      await container.read(groupListProvider.notifier).deleteGroup('ghost');

      final groups = await container.read(groupListProvider.future);
      expect(groups.length, 1);
    });

    // ─── setArmed ───────────────────────────────────────────────────────────

    test('setArmed(true) persists enabled = true and records arm call', () async {
      final repo = await _openRepo('set_armed_true');
      final scheduler = FakeAlarmScheduler();
      final container = _makeContainer(repo: repo, scheduler: scheduler);
      await container.read(groupListProvider.future); // ensure initial build

      await container.read(groupListProvider.notifier).addGroup(
            _makeGroup(id: 'g1', enabled: false),
          );
      final added = (await container.read(groupListProvider.future)).first;
      expect(added.enabled, isFalse);

      await container.read(groupListProvider.notifier).setArmed(added, true);

      // Persist check
      final groups = await container.read(groupListProvider.future);
      expect(groups.first.enabled, isTrue,
          reason: 'repo must persist enabled = true');

      // Scheduler check
      expect(scheduler.armCalls, hasLength(1),
          reason: 'scheduler.arm must have been called once');
      expect(scheduler.armCalls.first.id, 'g1');
      expect(scheduler.armedGroupIds.contains('g1'), isTrue);
      expect(scheduler.disarmCalls, isEmpty);
    });

    test('setArmed(false) persists enabled = false and records disarm call',
        () async {
      final repo = await _openRepo('set_armed_false');
      final scheduler = FakeAlarmScheduler();
      final container = _makeContainer(repo: repo, scheduler: scheduler);
      await container.read(groupListProvider.future); // ensure initial build

      await container.read(groupListProvider.notifier).addGroup(
            _makeGroup(id: 'g1', enabled: false),
          );
      final added = (await container.read(groupListProvider.future)).first;

      // Arm first so we have something to disarm
      await container.read(groupListProvider.notifier).setArmed(added, true);
      final armed =
          (await container.read(groupListProvider.future)).first;

      // Now disarm
      await container.read(groupListProvider.notifier).setArmed(armed, false);

      // Persist check
      final groups = await container.read(groupListProvider.future);
      expect(groups.first.enabled, isFalse,
          reason: 'repo must persist enabled = false');

      // Scheduler check
      expect(scheduler.disarmCalls, hasLength(1),
          reason: 'scheduler.disarm must have been called once');
      expect(scheduler.disarmCalls.first.id, 'g1');
      expect(scheduler.armedGroupIds.contains('g1'), isFalse);
    });

    test('arm call receives group with enabled = true', () async {
      final repo = await _openRepo('arm_receives_enabled');
      final scheduler = FakeAlarmScheduler();
      final container = _makeContainer(repo: repo, scheduler: scheduler);
      await container.read(groupListProvider.future); // ensure initial build

      await container.read(groupListProvider.notifier).addGroup(
            _makeGroup(id: 'g1', enabled: false),
          );
      final added = (await container.read(groupListProvider.future)).first;
      await container.read(groupListProvider.notifier).setArmed(added, true);

      // The group passed to arm must have enabled = true so the scheduler
      // treats it as armed (FakeAlarmScheduler checks group.enabled).
      expect(scheduler.armCalls.first.enabled, isTrue);
    });
  });

  // ─── nextAlarmProvider ────────────────────────────────────────────────────

  group('nextAlarmProvider', () {
    // Fixed UTC timezone for deterministic tests — wall-clock == UTC.
    late tz.Location utc;

    setUpAll(() {
      // 'Etc/UTC' is the canonical IANA name; 'UTC' is a link that may or may
      // not appear in the compiled timezone data shipped by the package.
      utc = tz.getLocation('Etc/UTC');
    });

    test('returns null when no groups exist', () async {
      final repo = await _openRepo('next_no_groups');
      final scheduler = FakeAlarmScheduler();
      // Fixed clock: 2026-01-15 05:00 UTC
      final fixedNow = DateTime.utc(2026, 1, 15, 5, 0);

      final container = _makeContainerWithClock(
        repo: repo,
        scheduler: scheduler,
        fixedNow: fixedNow,
        location: utc,
      );

      await container.read(groupListProvider.future); // wait for load
      final next = container.read(nextAlarmProvider);
      expect(next, isNull);
    });

    test('returns null when all groups are disabled', () async {
      final repo = await _openRepo('next_all_disabled');
      final scheduler = FakeAlarmScheduler();
      final fixedNow = DateTime.utc(2026, 1, 15, 5, 0);

      final container = _makeContainerWithClock(
        repo: repo,
        scheduler: scheduler,
        fixedNow: fixedNow,
        location: utc,
      );

      await container.read(groupListProvider.future); // ensure initial build
      // Add two groups, both disabled
      await container.read(groupListProvider.notifier).addGroup(
            _makeGroup(id: 'g1', enabled: false, timeMinutes: 360),
          );
      await container.read(groupListProvider.future);
      await container.read(groupListProvider.notifier).addGroup(
            _makeGroup(id: 'g2', enabled: false, timeMinutes: 420),
          );
      await container.read(groupListProvider.future);

      final next = container.read(nextAlarmProvider);
      expect(next, isNull);
    });

    test('picks the soonest alarm across two enabled groups', () async {
      final repo = await _openRepo('next_soonest');
      final scheduler = FakeAlarmScheduler();
      // Clock: 05:00 UTC — both alarms are in the future today.
      final fixedNow = DateTime.utc(2026, 1, 15, 5, 0);

      final container = _makeContainerWithClock(
        repo: repo,
        scheduler: scheduler,
        fixedNow: fixedNow,
        location: utc,
      );

      // Group A: 07:00 UTC — later
      final groupA = AlarmGroup(
        id: 'gA',
        name: 'Later',
        enabled: true,
        alarms: [
          Alarm(id: 'aA', osAlarmId: 0, timeMinutes: 420, order: 0),
        ],
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );
      // Group B: 06:00 UTC — sooner
      final groupB = AlarmGroup(
        id: 'gB',
        name: 'Sooner',
        enabled: true,
        alarms: [
          Alarm(id: 'aB', osAlarmId: 0, timeMinutes: 360, order: 0),
        ],
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );

      await container.read(groupListProvider.future); // ensure initial build
      await container.read(groupListProvider.notifier).addGroup(groupA);
      await container.read(groupListProvider.future);
      await container.read(groupListProvider.notifier).addGroup(groupB);
      await container.read(groupListProvider.future);

      final next = container.read(nextAlarmProvider);
      expect(next, isNotNull);
      // 06:00 UTC = 2026-01-15T06:00:00.000Z
      expect(next!.fireAtUtc, DateTime.utc(2026, 1, 15, 6, 0));
      expect(next.groupId, 'gB');
    });

    test('injected clock makes next-alarm computation deterministic', () async {
      final repo = await _openRepo('next_clock_inject');
      final scheduler = FakeAlarmScheduler();

      // Before the alarm: 05:00 UTC → next fire is 06:00 UTC today.
      final before = DateTime.utc(2026, 1, 15, 5, 0);
      // After the alarm: 07:00 UTC → next fire is 06:00 UTC TOMORROW.
      final after = DateTime.utc(2026, 1, 15, 7, 0);

      // Container A: clock is before the alarm
      final containerA = _makeContainerWithClock(
        repo: repo,
        scheduler: scheduler,
        fixedNow: before,
        location: utc,
      );

      // Upsert a 06:00 group directly into the repo so both containers share it
      final group = AlarmGroup(
        id: 'gC',
        name: 'Clock test',
        enabled: true,
        alarms: [
          Alarm(id: 'aC', osAlarmId: 1, timeMinutes: 360, order: 0),
        ],
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );
      await repo.upsert(group);

      await containerA.read(groupListProvider.future);
      final nextA = containerA.read(nextAlarmProvider);
      expect(nextA!.fireAtUtc, DateTime.utc(2026, 1, 15, 6, 0),
          reason: 'before alarm: should fire today at 06:00 UTC');

      // Container B: clock is after the alarm — next occurrence is tomorrow
      final containerB = ProviderContainer(
        overrides: [
          alarmRepositoryProvider.overrideWith((ref) async => repo),
          alarmSchedulerProvider.overrideWith((ref) => scheduler),
          clockProvider.overrideWith((ref) => () => after),
          timezoneLocationProvider.overrideWith((ref) => () => utc),
        ],
      );
      addTearDown(containerB.dispose);

      await containerB.read(groupListProvider.future);
      final nextB = containerB.read(nextAlarmProvider);
      expect(nextB!.fireAtUtc, DateTime.utc(2026, 1, 16, 6, 0),
          reason: 'after alarm: should fire tomorrow at 06:00 UTC');
    });

    test('label is null when alarm has no label', () async {
      final repo = await _openRepo('next_no_label');
      final scheduler = FakeAlarmScheduler();
      final fixedNow = DateTime.utc(2026, 1, 15, 5, 0);

      final container = _makeContainerWithClock(
        repo: repo,
        scheduler: scheduler,
        fixedNow: fixedNow,
        location: utc,
      );

      final group = AlarmGroup(
        id: 'gLabel',
        name: 'No label',
        enabled: true,
        alarms: [
          Alarm(id: 'aLabel', osAlarmId: 0, timeMinutes: 360, order: 0),
          // label is null by default
        ],
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );
      await container.read(groupListProvider.future); // ensure initial build
      await container.read(groupListProvider.notifier).addGroup(group);
      await container.read(groupListProvider.future);

      final next = container.read(nextAlarmProvider);
      expect(next, isNotNull);
      expect(next!.label, isNull);
    });

    test('label carries alarm label when set', () async {
      final repo = await _openRepo('next_with_label');
      final scheduler = FakeAlarmScheduler();
      final fixedNow = DateTime.utc(2026, 1, 15, 5, 0);

      final container = _makeContainerWithClock(
        repo: repo,
        scheduler: scheduler,
        fixedNow: fixedNow,
        location: utc,
      );

      final group = AlarmGroup(
        id: 'gLbl2',
        name: 'With label',
        enabled: true,
        alarms: [
          Alarm(
            id: 'aLbl2',
            osAlarmId: 0,
            timeMinutes: 360,
            label: 'Wake up gently',
            order: 0,
          ),
        ],
        createdAt: DateTime.utc(2026, 1, 1),
        updatedAt: DateTime.utc(2026, 1, 1),
      );
      await container.read(groupListProvider.future); // ensure initial build
      await container.read(groupListProvider.notifier).addGroup(group);
      await container.read(groupListProvider.future);

      final next = container.read(nextAlarmProvider);
      expect(next!.label, 'Wake up gently');
    });
  });

  // ─── NextAlarm value type ──────────────────────────────────────────────────

  group('NextAlarm value type', () {
    test('equality holds for identical fields', () {
      final a = NextAlarm(
        fireAtUtc: DateTime.utc(2026, 1, 15, 6),
        groupId: 'g1',
        label: 'test',
      );
      final b = NextAlarm(
        fireAtUtc: DateTime.utc(2026, 1, 15, 6),
        groupId: 'g1',
        label: 'test',
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('inequality when a field differs', () {
      final a = NextAlarm(
        fireAtUtc: DateTime.utc(2026, 1, 15, 6),
        groupId: 'g1',
      );
      final b = NextAlarm(
        fireAtUtc: DateTime.utc(2026, 1, 15, 7),
        groupId: 'g1',
      );
      expect(a, isNot(b));
    });
  });

  // ─── GroupList lifecycle ──────────────────────────────────────────────────

  group('lifecycle', () {
    // Thursday 2026-01-15, 05:00 UTC; zone Etc/UTC.
    late tz.Location utc;
    setUp(() => utc = tz.getLocation('Etc/UTC'));

    AlarmGroup weekday({
      String id = 'g1',
      bool enabled = true,
      Set<Weekday> repeatDays = const {
        Weekday.monday,
        Weekday.tuesday,
        Weekday.wednesday,
        Weekday.thursday,
        Weekday.friday,
      },
      DateTime? skipDate,
    }) {
      final t = DateTime.utc(2026, 1, 1);
      return AlarmGroup(
        id: id,
        name: 'Weekday wake',
        enabled: enabled,
        repeatDays: repeatDays,
        skipDate: skipDate,
        alarms: const [
          Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0),
          Alarm(id: 'a2', osAlarmId: 2, timeMinutes: 367, order: 1),
          Alarm(id: 'a3', osAlarmId: 3, timeMinutes: 373, order: 2),
        ],
        createdAt: t,
        updatedAt: t,
      );
    }

    ({ProviderContainer c, InMemoryAlarmRepository repo, FakeAlarmScheduler s})
        rig({DateTime? now}) {
      final repo = InMemoryAlarmRepository();
      final scheduler = FakeAlarmScheduler();
      final c = ProviderContainer(
        overrides: [
          alarmRepositoryProvider.overrideWith((ref) async => repo),
          alarmSchedulerProvider.overrideWith((ref) => scheduler),
          clockProvider.overrideWith(
            (ref) => () => now ?? DateTime.utc(2026, 1, 15, 5, 0),
          ),
          timezoneLocationProvider.overrideWith((ref) => () => utc),
        ],
      );
      addTearDown(c.dispose);
      return (c: c, repo: repo, s: scheduler);
    }

    test('updateGroup on an armed group re-arms, then reconciles', () async {
      final r = rig();
      await r.repo.upsert(weekday());
      await r.c.read(groupListProvider.notifier).updateGroup(weekday());
      expect(r.s.armCalls, hasLength(1));
      expect(r.s.reconcileCalls, hasLength(1));
    });

    test('updateGroup persists nothing when arming fails', () async {
      final r = rig();
      await r.repo.upsert(weekday());
      r.s.armError = const ExactAlarmPermissionException();
      final edited = weekday().copyWith(name: 'Renamed');
      await expectLater(
        r.c.read(groupListProvider.notifier).updateGroup(edited),
        throwsA(isA<ExactAlarmPermissionException>()),
      );
      expect(r.repo.getById('g1')!.name, 'Weekday wake');
    });

    test('deleteGroup disarms and removes', () async {
      final r = rig();
      await r.repo.upsert(weekday());
      await r.c.read(groupListProvider.notifier).deleteGroup('g1');
      expect(r.s.disarmCalls, hasLength(1));
      expect(r.repo.getAll(), isEmpty);
    });

    test('skipNext skips today; clearSkip restores it', () async {
      final r = rig();
      await r.repo.upsert(weekday());
      final notifier = r.c.read(groupListProvider.notifier);

      await notifier.skipNext('g1');
      expect(r.repo.getById('g1')!.skipDate, DateTime.utc(2026, 1, 15));
      await r.c.read(groupListProvider.future);
      expect(r.c.read(nextAlarmProvider)!.fireAtUtc,
          DateTime.utc(2026, 1, 16, 6, 0));

      await notifier.clearSkip('g1');
      await r.c.read(groupListProvider.future);
      expect(r.c.read(nextAlarmProvider)!.fireAtUtc,
          DateTime.utc(2026, 1, 15, 6, 0));
    });

    test("stopRemaining on a repeating group skips the rest of today",
        () async {
      final r = rig(now: DateTime.utc(2026, 1, 15, 6, 7));
      await r.repo.upsert(weekday());
      await r.c.read(groupListProvider.notifier).stopRemaining(weekday());
      expect(r.s.stopAllRemainingCalls, hasLength(1));
      final stored = r.repo.getById('g1')!;
      expect(stored.skipDate, DateTime.utc(2026, 1, 15));
      expect(stored.enabled, isTrue);
    });

    test('stopRemaining on a one-shot group disarms it', () async {
      final r = rig(now: DateTime.utc(2026, 1, 15, 6, 7));
      final oneShot = weekday(repeatDays: const {});
      await r.repo.upsert(oneShot);
      await r.c.read(groupListProvider.notifier).stopRemaining(oneShot);
      expect(r.repo.getById('g1')!.enabled, isFalse);
    });

    test('reconcile clears a past skip and disarms consumed one-shots',
        () async {
      final r = rig();
      await r.repo.upsert(weekday(skipDate: DateTime.utc(2026, 1, 14)));
      await r.repo.upsert(weekday(id: 'g2', repeatDays: const {}));
      r.s.consumedToReturn = {'g2'};

      await r.c.read(groupListProvider.notifier).reconcile();

      expect(r.repo.getById('g1')!.skipDate, isNull);
      expect(r.repo.getById('g2')!.enabled, isFalse);
    });

    test('importGroups adds new, disarmed copies with fresh ids', () async {
      final r = rig();
      final g1 = weekday();
      await r.repo.upsert(g1);
      // Push the counter past g1's ids, as allocation would have.
      for (var i = 0; i < 3; i++) {
        r.repo.allocateOsAlarmId();
      }

      final n = await r.c
          .read(groupListProvider.notifier)
          .importGroups(importConfig(exportConfig([g1])));

      expect(n, 1);
      final all = r.repo.getAll();
      expect(all, hasLength(2));
      final added = all.singleWhere((g) => g.id != 'g1');
      expect(added.enabled, isFalse);
      final g1Ids = g1.alarms.map((a) => a.osAlarmId).toSet();
      expect(added.alarms.map((a) => a.osAlarmId).toSet().intersection(g1Ids),
          isEmpty);
    });

    test('mutations are serialized: reconcile never sees a half-armed group',
        () async {
      final r = rig();
      final g = weekday(enabled: false);
      await r.repo.upsert(g);
      final notifier = r.c.read(groupListProvider.notifier);

      await Future.wait([notifier.setArmed(g, true), notifier.reconcile()]);

      final last = r.s.reconcileCalls.last.singleWhere((x) => x.id == 'g1');
      expect(last.enabled, isTrue);
    });
  });
}
