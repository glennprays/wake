import 'dart:io';

// Hide the package's `Alarm` so the model's `Alarm` wins; we still name
// `AlarmSettings` for the fake api.
import 'package:alarm/alarm.dart' hide Alarm;
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/data/alarm_repository.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/alarm_settings_mapper.dart';
import 'package:wake/services/android_scheduler.dart';
import 'package:wake/services/exact_alarm_permission.dart';

/// Records the plugin calls instead of crossing the method channel.
class _FakeAlarmApi implements AlarmApi {
  final List<AlarmSettings> setCalls = [];
  final List<int> stopCalls = [];

  /// Ordered log of ('set'|'stop', id) for cancel-then-set assertions.
  final List<(String, int)> log = [];

  @override
  Future<bool> set(AlarmSettings settings) async {
    setCalls.add(settings);
    log.add(('set', settings.id));
    return true;
  }

  @override
  Future<bool> stop(int id) async {
    stopCalls.add(id);
    log.add(('stop', id));
    return true;
  }

  List<int> get setIds => setCalls.map((s) => s.id).toList();
}

class _FakeGate implements ExactAlarmGate {
  _FakeGate(this.granted);
  bool granted;
  @override
  Future<bool> canScheduleExactAlarms() async => granted;
  @override
  Future<void> openSettings() async {}
}

void main() {
  late tz.Location ny;

  setUpAll(() {
    tzdata.initializeTimeZones();
    ny = tz.getLocation('America/New_York');
  });

  // 2024-06-01 09:00 UTC = 05:00 America/New_York (EDT). A 06:00 alarm is still
  // ahead, so a one-shot group fires today — deterministic.
  final fixedNow = DateTime.utc(2024, 6, 1, 9, 0);

  AlarmGroup makeGroup({
    String id = 'g1',
    bool enabled = true,
    List<Alarm>? alarms,
  }) {
    final t = DateTime.utc(2024, 1, 1);
    return AlarmGroup(
      id: id,
      name: 'Morning',
      enabled: enabled,
      alarms: alarms ??
          const [
            Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0),
            Alarm(id: 'a2', osAlarmId: 2, timeMinutes: 367, order: 1),
          ],
      createdAt: t,
      updatedAt: t,
    );
  }

  AndroidAlarmScheduler makeScheduler({
    required _FakeAlarmApi api,
    required _FakeGate gate,
    AlarmRepository? repo,
  }) =>
      AndroidAlarmScheduler(
        repository: repo ?? AlarmRepository(),
        resolveLocation: () => ny,
        exactAlarmGate: gate,
        alarmApi: api,
        clock: () => fixedNow,
      );

  group('arm', () {
    test('schedules one exact alarm per enabled chain step', () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(true));

      await sched.arm(makeGroup());

      expect(api.setIds, [1, 2]);
      expect(api.stopCalls, isEmpty);
    });

    test('blocks arming with a fix-pointing error when capability is off',
        () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(false));

      await expectLater(
        sched.arm(makeGroup()),
        throwsA(isA<ExactAlarmPermissionException>()),
      );
      expect(api.setCalls, isEmpty, reason: 'nothing scheduled when blocked');
    });

    test('disabled group is a no-op and never consults the gate', () async {
      final api = _FakeAlarmApi();
      // A denying gate would throw if consulted — it must not be.
      final sched = makeScheduler(api: api, gate: _FakeGate(false));

      await sched.arm(makeGroup(enabled: false));

      expect(api.setCalls, isEmpty);
      expect(api.stopCalls, isEmpty);
    });

    test('group with no enabled alarms is a no-op', () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(false));

      await sched.arm(makeGroup(alarms: const [
        Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, enabled: false, order: 0),
      ]));

      expect(api.setCalls, isEmpty);
    });
  });

  group('disarm', () {
    test('stops each chain id and its snooze id', () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(true));

      await sched.disarm(makeGroup());

      expect(api.stopCalls, [1, snoozeIdFor(1), 2, snoozeIdFor(2)]);
      expect(api.setCalls, isEmpty);
    });
  });

  group('rearmAll', () {
    test('cancel-then-set for each enabled group, skipping disabled', () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(true));

      await sched.rearmAll([
        makeGroup(id: 'g1'),
        makeGroup(id: 'g2', enabled: false),
      ]);

      // Only g1 (enabled). Each id is stopped immediately before being set.
      expect(api.log, [
        ('stop', 1),
        ('set', 1),
        ('stop', 2),
        ('set', 2),
      ]);
    });

    test('degrades gracefully (no calls) when capability is revoked', () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(false));

      await sched.rearmAll([makeGroup()]);

      expect(api.log, isEmpty);
    });

    test('idempotent: re-running never double-schedules an id', () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(true));

      await sched.rearmAll([makeGroup()]);
      await sched.rearmAll([makeGroup()]);

      // Each run sets each id exactly once (prior instance cancelled first).
      expect(api.setIds, [1, 2, 1, 2]);
    });
  });

  group('stop', () {
    test('silences exactly the given osAlarmId and schedules nothing',
        () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(true));

      await sched.stop(2);

      // Single-alarm silence: only id 2, not its snooze id, not the chain.
      expect(api.stopCalls, [2]);
      expect(api.setCalls, isEmpty);
    });
  });

  group('snooze', () {
    const alarm = Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0);

    test('cancels any prior snooze, then sets a one-shot at now + duration',
        () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(true));

      await sched.snooze(
        alarm: alarm,
        group: makeGroup(),
        duration: const Duration(minutes: 5),
      );

      expect(api.stopCalls, [snoozeIdFor(1)]);
      expect(api.setCalls, hasLength(1));
      final s = api.setCalls.single;
      expect(s.id, snoozeIdFor(1));
      expect(
        s.dateTime.isAtSameMomentAs(
          fixedNow.add(const Duration(minutes: 5)),
        ),
        isTrue,
      );
    });

    test('stop precedes set so it never double-rings', () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(true));

      await sched.snooze(
        alarm: alarm,
        group: makeGroup(),
        duration: const Duration(minutes: 9),
      );

      expect(api.log, [('stop', snoozeIdFor(1)), ('set', snoozeIdFor(1))]);
    });
  });

  group('stopAllRemaining', () {
    test('cancels chain + snooze ids without scheduling anything', () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(true));

      await sched.stopAllRemaining(makeGroup());

      expect(api.stopCalls, [1, snoozeIdFor(1), 2, snoozeIdFor(2)]);
      expect(api.setCalls, isEmpty);
    });
  });

  group('rearmAllFromRepository', () {
    test('reads persisted groups and arms the enabled ones', () async {
      final repo = await _openRepo('rearm');
      addTearDown(repo.close);
      await repo.upsert(makeGroup(id: 'g1'));
      await repo.upsert(makeGroup(id: 'g2', enabled: false));

      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(true), repo: repo);

      await sched.rearmAllFromRepository();

      // g1 enabled → both steps set; g2 disabled → skipped.
      expect(api.setIds, [1, 2]);
    });
  });
}

/// Opens a fresh [AlarmRepository] in a unique temp dir, with a sandbox-safe
/// fallback (mirrors the repository test helper).
Future<AlarmRepository> _openRepo(String label) async {
  Directory dir;
  try {
    dir = await Directory.systemTemp.createTemp('hive_wake_sched_$label');
  } catch (_) {
    final base = Directory(
      '${Directory.current.path}/.dart_tool/hive_test/$label'
      '_${DateTime.now().microsecondsSinceEpoch}',
    );
    await base.create(recursive: true);
    dir = base;
  }
  final repo = AlarmRepository();
  await repo.init(hivePath: dir.path);
  return repo;
}
