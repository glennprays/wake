import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/scheduling_planner.dart';

void main() {
  late tz.Location ny;

  setUpAll(() {
    tzdata.initializeTimeZones();
    ny = tz.getLocation('America/New_York');
  });

  tz.TZDateTime at(int y, int mo, int d, [int h = 0, int mi = 0]) =>
      tz.TZDateTime(ny, y, mo, d, h, mi);

  Alarm alarm({
    required String id,
    required int osAlarmId,
    required int timeMinutes,
    bool enabled = true,
    int order = 0,
  }) =>
      Alarm(
        id: id,
        osAlarmId: osAlarmId,
        timeMinutes: timeMinutes,
        enabled: enabled,
        order: order,
      );

  AlarmGroup makeGroup({
    String id = 'g1',
    bool enabled = true,
    required List<Alarm> alarms,
    Set<Weekday> repeatDays = const {},
    DateTime? skipDate,
  }) =>
      AlarmGroup(
        id: id,
        name: 'Morning',
        enabled: enabled,
        alarms: alarms,
        repeatDays: repeatDays,
        skipDate: skipDate,
        createdAt: DateTime.utc(2024),
        updatedAt: DateTime.utc(2024),
      );

  // A typical staggered chain: 06:00 / 06:07 / 06:13.
  List<Alarm> staggeredChain() => [
        alarm(id: 'a1', osAlarmId: 101, timeMinutes: 360, order: 0),
        alarm(id: 'a2', osAlarmId: 102, timeMinutes: 367, order: 1),
        alarm(id: 'a3', osAlarmId: 103, timeMinutes: 373, order: 2),
      ];

  // ─── ScheduledAlarm value type ──────────────────────────────────────────────

  group('ScheduledAlarm', () {
    test('value equality over all fields', () {
      final a = ScheduledAlarm(
        osAlarmId: 101,
        fireAtUtc: DateTime.utc(2024, 6, 10, 10, 0),
        groupId: 'g1',
        alarmId: 'a1',
      );
      final b = ScheduledAlarm(
        osAlarmId: 101,
        fireAtUtc: DateTime.utc(2024, 6, 10, 10, 0),
        groupId: 'g1',
        alarmId: 'a1',
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('inequality when a field differs', () {
      final a = ScheduledAlarm(
        osAlarmId: 101,
        fireAtUtc: DateTime.utc(2024, 6, 10, 10, 0),
        groupId: 'g1',
        alarmId: 'a1',
      );
      final differentFire = ScheduledAlarm(
        osAlarmId: 101,
        fireAtUtc: DateTime.utc(2024, 6, 10, 10, 7),
        groupId: 'g1',
        alarmId: 'a1',
      );
      expect(a, isNot(differentFire));
    });
  });

  // ─── planGroup ──────────────────────────────────────────────────────────────

  group('planGroup', () {
    test('staggered group → distinct osAlarmIds, ascending fire times', () {
      final g = makeGroup(alarms: staggeredChain());
      final plan = planGroup(g, location: ny, now: at(2024, 6, 10, 5, 0));

      expect(plan, hasLength(3));
      expect(plan.map((s) => s.osAlarmId).toSet(), {101, 102, 103});

      // Ascending fire times.
      for (var i = 1; i < plan.length; i++) {
        expect(plan[i].fireAtUtc.isAfter(plan[i - 1].fireAtUtc), isTrue);
      }

      // EDT (UTC-4) in June: 06:00 → 10:00 UTC, etc.
      expect(plan[0].fireAtUtc, DateTime.utc(2024, 6, 10, 10, 0));
      expect(plan[1].fireAtUtc, DateTime.utc(2024, 6, 10, 10, 7));
      expect(plan[2].fireAtUtc, DateTime.utc(2024, 6, 10, 10, 13));

      // Carries group + alarm identity; fire time is UTC.
      expect(plan[0].groupId, 'g1');
      expect(plan[0].alarmId, 'a1');
      expect(plan.every((s) => s.fireAtUtc.isUtc), isTrue);
    });

    test('disabled alarm is excluded from the plan', () {
      final g = makeGroup(alarms: [
        alarm(id: 'a1', osAlarmId: 101, timeMinutes: 360, order: 0),
        alarm(
            id: 'a2',
            osAlarmId: 102,
            timeMinutes: 367,
            order: 1,
            enabled: false),
        alarm(id: 'a3', osAlarmId: 103, timeMinutes: 373, order: 2),
      ]);
      final plan = planGroup(g, location: ny, now: at(2024, 6, 10, 5, 0));

      expect(plan.map((s) => s.osAlarmId).toSet(), {101, 103});
    });

    test('disabled group → empty plan', () {
      final g = makeGroup(enabled: false, alarms: staggeredChain());
      expect(planGroup(g, location: ny, now: at(2024, 6, 10, 5, 0)), isEmpty);
    });

    test('group with no enabled alarms → empty plan', () {
      final g = makeGroup(alarms: [
        alarm(
            id: 'a1',
            osAlarmId: 101,
            timeMinutes: 360,
            order: 0,
            enabled: false),
      ]);
      expect(planGroup(g, location: ny, now: at(2024, 6, 10, 5, 0)), isEmpty);
    });

    test('empty alarm list → empty plan', () {
      final g = makeGroup(alarms: const []);
      expect(planGroup(g, location: ny, now: at(2024, 6, 10, 5, 0)), isEmpty);
    });

    test('idempotent: same inputs produce an identical plan', () {
      final g = makeGroup(alarms: staggeredChain());
      final now = at(2024, 6, 10, 5, 0);
      final first = planGroup(g, location: ny, now: now);
      final second = planGroup(g, location: ny, now: now);
      expect(first, second); // ScheduledAlarm equality → no double-schedule
    });

    test('no duplicate osAlarmIds in a plan', () {
      final g = makeGroup(alarms: staggeredChain());
      final plan = planGroup(g, location: ny, now: at(2024, 6, 10, 5, 0));
      final ids = plan.map((s) => s.osAlarmId).toList();
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('duplicate osAlarmId among enabled alarms throws', () {
      final g = makeGroup(alarms: [
        alarm(id: 'a1', osAlarmId: 101, timeMinutes: 360, order: 0),
        alarm(id: 'a2', osAlarmId: 101, timeMinutes: 367, order: 1),
      ]);
      expect(
        () => planGroup(g, location: ny, now: at(2024, 6, 10, 5, 0)),
        throwsArgumentError,
      );
    });

    test('skipDate honored end-to-end → every alarm rolls to next day', () {
      final g = makeGroup(
        alarms: staggeredChain(),
        skipDate: DateTime.utc(2024, 6, 10),
      );
      final plan = planGroup(g, location: ny, now: at(2024, 6, 10, 5, 0));

      expect(plan, hasLength(3));
      // All three roll to 2024-06-11 (skipped 06-10).
      expect(plan[0].fireAtUtc, DateTime.utc(2024, 6, 11, 10, 0));
      expect(plan[1].fireAtUtc, DateTime.utc(2024, 6, 11, 10, 7));
      expect(plan[2].fireAtUtc, DateTime.utc(2024, 6, 11, 10, 13));
    });
  });
}
