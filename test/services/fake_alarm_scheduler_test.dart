import 'package:flutter_test/flutter_test.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/alarm_scheduler.dart';
import 'package:wake/services/fake_alarm_scheduler.dart';

void main() {
  AlarmGroup makeGroup({String id = 'g1', bool enabled = true}) {
    final now = DateTime.utc(2024, 1, 1);
    return AlarmGroup(
      id: id,
      name: 'Morning',
      enabled: enabled,
      alarms: const [
        Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0),
      ],
      createdAt: now,
      updatedAt: now,
    );
  }

  test('is an AlarmScheduler', () {
    expect(FakeAlarmScheduler(), isA<AlarmScheduler>());
  });

  test('arm records the group and marks an enabled group armed', () async {
    final fake = FakeAlarmScheduler();
    final group = makeGroup();

    await fake.arm(group);

    expect(fake.armCalls, [group]);
    expect(fake.isArmed('g1'), isTrue);
    expect(fake.armedGroupIds, {'g1'});
  });

  test('arm does not mark a disabled group armed', () async {
    final fake = FakeAlarmScheduler();
    await fake.arm(makeGroup(enabled: false));
    expect(fake.armCalls, hasLength(1));
    expect(fake.isArmed('g1'), isFalse);
  });

  test('disarm records the group and clears armed state', () async {
    final fake = FakeAlarmScheduler();
    final group = makeGroup();
    await fake.arm(group);

    await fake.disarm(group);

    expect(fake.disarmCalls, [group]);
    expect(fake.isArmed('g1'), isFalse);
  });

  test('rearmAll records the list and arms each enabled group', () async {
    final fake = FakeAlarmScheduler();
    final enabled = makeGroup(id: 'g1');
    final disabled = makeGroup(id: 'g2', enabled: false);

    await fake.rearmAll([enabled, disabled]);

    expect(fake.rearmAllCalls, hasLength(1));
    expect(fake.rearmAllCalls.single, [enabled, disabled]);
    expect(fake.isArmed('g1'), isTrue);
    expect(fake.isArmed('g2'), isFalse);
  });

  test('stop records the silenced osAlarmId, in call order', () async {
    final fake = FakeAlarmScheduler();

    await fake.stop(7);
    await fake.stop(3);

    expect(fake.stopCalls, [7, 3]);
  });

  test('snooze records alarm, group, and duration', () async {
    final fake = FakeAlarmScheduler();
    final group = makeGroup();
    final alarm = group.alarms.first;

    await fake.snooze(
      alarm: alarm,
      group: group,
      duration: const Duration(minutes: 5),
    );

    expect(fake.snoozeCalls, hasLength(1));
    final call = fake.snoozeCalls.single;
    expect(call.alarm, alarm);
    expect(call.group, group);
    expect(call.duration, const Duration(minutes: 5));
  });

  test('stopAllRemaining records the group and leaves it armed', () async {
    final fake = FakeAlarmScheduler();
    final group = makeGroup();
    await fake.arm(group);

    await fake.stopAllRemaining(group);

    expect(fake.stopAllRemainingCalls, [group]);
    // Group remains armed for future recurrence.
    expect(fake.isArmed('g1'), isTrue);
  });

  test('reset clears all recorded calls and armed state', () async {
    final fake = FakeAlarmScheduler();
    final group = makeGroup();
    await fake.arm(group);
    await fake.disarm(group);
    await fake.stop(1);
    await fake.stopAllRemaining(group);

    fake.reset();

    expect(fake.armCalls, isEmpty);
    expect(fake.disarmCalls, isEmpty);
    expect(fake.rearmAllCalls, isEmpty);
    expect(fake.stopCalls, isEmpty);
    expect(fake.snoozeCalls, isEmpty);
    expect(fake.stopAllRemainingCalls, isEmpty);
    expect(fake.armedGroupIds, isEmpty);
  });
}
