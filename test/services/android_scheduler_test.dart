import 'dart:async';

// Hide the package's `Alarm` so the model's `Alarm` wins; we still name
// `AlarmSettings` for the fake api.
import 'package:alarm/alarm.dart' hide Alarm;
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/alarm_scheduler.dart';
import 'package:wake/services/alarm_settings_mapper.dart';
import 'package:wake/services/android_scheduler.dart';
import 'package:wake/services/exact_alarm_permission.dart';
import 'package:wake/services/scheduling_planner.dart';

/// Records the plugin calls instead of crossing the method channel, and keeps
/// a [stored] view of what the plugin would hold.
class _FakeAlarmApi implements AlarmApi {
  final List<AlarmSettings> setCalls = [];
  final List<int> stopCalls = [];

  /// Ordered log of ('set'|'stop', id) for cancel-then-set assertions.
  final List<(String, int)> log = [];

  /// The plugin's stored alarms, updated by [set] and [stop].
  final Map<int, AlarmSettings> stored = {};

  final ringingController = StreamController<List<AlarmSettings>>.broadcast();

  @override
  Future<bool> set(AlarmSettings settings) async {
    setCalls.add(settings);
    log.add(('set', settings.id));
    stored[settings.id] = settings;
    return true;
  }

  @override
  Future<bool> stop(int id) async {
    stopCalls.add(id);
    log.add(('stop', id));
    stored.remove(id);
    return true;
  }

  @override
  Future<List<AlarmSettings>> getAlarms() async => stored.values.toList();

  @override
  Stream<List<AlarmSettings>> get ringing => ringingController.stream;

  List<int> get setIds => setCalls.map((s) => s.id).toList();

  void clearLog() {
    setCalls.clear();
    stopCalls.clear();
    log.clear();
  }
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
    Set<Weekday> repeatDays = const {},
    String soundId = 'pulse',
  }) {
    final t = DateTime.utc(2024, 1, 1);
    return AlarmGroup(
      id: id,
      name: 'Morning',
      enabled: enabled,
      repeatDays: repeatDays,
      soundId: soundId,
      alarms:
          alarms ??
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
  }) => AndroidAlarmScheduler(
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

    test(
      'blocks arming with a fix-pointing error when capability is off',
      () async {
        final api = _FakeAlarmApi();
        final sched = makeScheduler(api: api, gate: _FakeGate(false));

        await expectLater(
          sched.arm(makeGroup()),
          throwsA(isA<ExactAlarmPermissionException>()),
        );
        expect(api.setCalls, isEmpty, reason: 'nothing scheduled when blocked');
      },
    );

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

      await sched.arm(
        makeGroup(
          alarms: const [
            Alarm(
              id: 'a1',
              osAlarmId: 1,
              timeMinutes: 360,
              enabled: false,
              order: 0,
            ),
          ],
        ),
      );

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

  AlarmSettings storedAt(int id, DateTime at, {String g = 'g1'}) =>
      toAlarmSettings(
        ScheduledAlarm(osAlarmId: id, fireAtUtc: at, groupId: g, alarmId: 'x'),
        makeGroup(),
      );

  group('reconcile', () {
    const daily = {...Weekday.values};

    test('schedules a repeating group once, then is a no-op', () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(true));
      final g = makeGroup(repeatDays: daily);

      expect(await sched.reconcile([g]), isEmpty);
      expect(api.setIds, [1, 2]);
      expect(api.stopCalls, isEmpty);

      api.clearLog();
      expect(await sched.reconcile([g]), isEmpty);
      expect(api.setCalls, isEmpty);
      expect(api.stopCalls, isEmpty);
    });

    test('leaves a ringing / just-due alarm alone', () async {
      final api = _FakeAlarmApi();
      api.stored[1] = storedAt(
        1,
        fixedNow.subtract(const Duration(minutes: 1)),
      );
      final sched = makeScheduler(api: api, gate: _FakeGate(true));

      await sched.reconcile([makeGroup(repeatDays: daily)]);

      expect(api.setIds, [2]);
      expect(api.stopCalls, isEmpty);
    });

    test('stops orphans but never the test alarm', () async {
      final api = _FakeAlarmApi();
      final later = fixedNow.add(const Duration(hours: 1));
      api.stored[9] = storedAt(9, later);
      api.stored[-10] = storedAt(-10, later);
      api.stored[testOsAlarmId] = storedAt(testOsAlarmId, later);
      final sched = makeScheduler(api: api, gate: _FakeGate(true));

      await sched.reconcile([makeGroup(repeatDays: daily)]);

      expect(api.stopCalls, unorderedEquals([9, -10]));
    });

    test('a disabled group has its stored alarms stopped', () async {
      final api = _FakeAlarmApi();
      final later = fixedNow.add(const Duration(hours: 1));
      api.stored[1] = storedAt(1, later);
      api.stored[2] = storedAt(2, later);
      final sched = makeScheduler(api: api, gate: _FakeGate(true));

      await sched.reconcile([makeGroup(enabled: false, repeatDays: daily)]);

      expect(api.stopCalls, unorderedEquals([1, 2]));
      expect(api.setCalls, isEmpty);
    });

    test('a fully fired one-shot group is reported consumed', () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(true));

      expect(await sched.reconcile([makeGroup()]), {'g1'});
      expect(api.setCalls, isEmpty);
    });

    test('a one-shot group mid-chain is not re-armed nor consumed', () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(true));
      final g = makeGroup();
      // Arm, then drop id 2 as if it had already fired and been stopped.
      await sched.arm(g);
      api.stored.remove(2);
      api.clearLog();

      expect(await sched.reconcile([g]), isEmpty);
      expect(api.setIds, isNot(contains(2)));
    });

    test('degrades gracefully (no calls) when capability is revoked', () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(false));

      expect(await sched.reconcile([makeGroup(repeatDays: daily)]), isEmpty);

      expect(api.log, isEmpty);
    });

    test('a changed sound re-sets every alarm', () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(true));
      await sched.reconcile([makeGroup(repeatDays: daily)]);
      api.clearLog();

      await sched.reconcile([makeGroup(repeatDays: daily, soundId: 'sonar')]);

      expect(api.setIds, [1, 2]);
      expect(api.setCalls.first.assetAudioPath, 'assets/sounds/sonar.mp3');
    });
  });

  group('watchRinging', () {
    test('decodes payloads and stops undecodable alarms', () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(true));
      final at = DateTime.utc(2024, 6, 1, 10);
      final first = sched.watchRinging().first;

      api.ringingController.add([
        toAlarmSettings(
          ScheduledAlarm(
            osAlarmId: -2,
            fireAtUtc: at,
            groupId: 'g1',
            alarmId: 'a1',
          ),
          makeGroup(),
        ),
        storedAt(5, at).copyWith(payload: () => 'g1'),
      ]);

      final ringing = await first;
      expect(ringing, [
        RingingAlarm(
          osAlarmId: -2,
          groupId: 'g1',
          alarmId: 'a1',
          firedAt: at.toLocal(),
          isSnooze: true,
          isTest: false,
        ),
      ]);
      expect(api.stopCalls, [5]);
    });
  });

  group('test', () {
    test('rings the reserved test id two seconds from now', () async {
      final api = _FakeAlarmApi();
      final sched = makeScheduler(api: api, gate: _FakeGate(true));

      await sched.test(makeGroup());

      final s = api.setCalls.single;
      expect(s.id, testOsAlarmId);
      expect(
        s.dateTime.isAtSameMomentAs(fixedNow.add(const Duration(seconds: 2))),
        isTrue,
      );
    });
  });

  group('stop', () {
    test(
      'silences exactly the given osAlarmId and schedules nothing',
      () async {
        final api = _FakeAlarmApi();
        final sched = makeScheduler(api: api, gate: _FakeGate(true));

        await sched.stop(2);

        // Single-alarm silence: only id 2, not its snooze id, not the chain.
        expect(api.stopCalls, [2]);
        expect(api.setCalls, isEmpty);
      },
    );
  });

  group('snooze', () {
    const alarm = Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0);

    test(
      'cancels any prior snooze, then sets a one-shot at now + duration',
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
          s.dateTime.isAtSameMomentAs(fixedNow.add(const Duration(minutes: 5))),
          isTrue,
        );
      },
    );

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
}
