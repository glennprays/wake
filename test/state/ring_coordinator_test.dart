/// Host tests for the ring bridge: OS ringing set → ringing session, and the
/// reconcile triggers around it.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/alarm_scheduler.dart';
import 'package:wake/services/fake_alarm_scheduler.dart';
import 'package:wake/state/alarm_repository_provider.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/state/clock_provider.dart';
import 'package:wake/state/ring_coordinator.dart';
import 'package:wake/state/ringing_controller.dart';
import 'package:wake/state/system_events_provider.dart';
import 'package:wake/state/timer_factory_provider.dart';

import '../support/fake_timer_factory.dart';
import '../support/in_memory_alarm_repository.dart';

AlarmGroup _group({bool escalate = false}) {
  final t = DateTime.utc(2026, 1, 1);
  return AlarmGroup(
    id: 'g1',
    name: 'Weekday wake',
    enabled: true,
    escalate: escalate,
    repeatDays: const {Weekday.thursday},
    alarms: const [
      Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0),
      Alarm(id: 'a2', osAlarmId: 2, timeMinutes: 367, order: 1),
      Alarm(id: 'a3', osAlarmId: 3, timeMinutes: 373, order: 2),
    ],
    createdAt: t,
    updatedAt: t,
  );
}

RingingAlarm _ring(
  int os,
  String alarmId, {
  String groupId = 'g1',
  int minute = 0,
}) =>
    RingingAlarm(
      osAlarmId: os,
      groupId: groupId,
      alarmId: alarmId,
      firedAt: DateTime.utc(2026, 1, 15, 6, minute),
      isSnooze: os < 0,
      isTest: false,
    );

typedef _Rig = ({
  ProviderContainer c,
  FakeAlarmScheduler s,
  FakeTimerFactory timer,
  StreamController<String> events,
});

Future<_Rig> _rig({AlarmGroup? group}) async {
  final repo = InMemoryAlarmRepository();
  await repo.upsert(group ?? _group());
  final scheduler = FakeAlarmScheduler();
  final timer = FakeTimerFactory();
  final events = StreamController<String>.broadcast();
  addTearDown(events.close);
  final c = ProviderContainer(
    overrides: [
      alarmRepositoryProvider.overrideWith((ref) async => repo),
      alarmSchedulerProvider.overrideWith((ref) => scheduler),
      timerFactoryProvider.overrideWith((ref) => timer.call),
      clockProvider.overrideWith((ref) => () => DateTime.utc(2026, 1, 15, 6)),
      timezoneLocationProvider.overrideWith(
        (ref) => () => tz.getLocation('Etc/UTC'),
      ),
      systemEventSourceProvider.overrideWith((ref) => () => events.stream),
    ],
  );
  addTearDown(c.dispose);
  await c.read(ringCoordinatorProvider.future);
  return (c: c, s: scheduler, timer: timer, events: events);
}

/// Lets the queued ringing handler and the reconcile queue drain.
Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  setUpAll(tzdata.initializeTimeZones);

  test('start reconciles once', () async {
    final r = await _rig();
    expect(r.s.reconcileCalls, hasLength(1));
  });

  test('a ring presents its alarm and reconciles', () async {
    final r = await _rig();
    r.s.emitRinging([_ring(2, 'a2', minute: 7)]);
    await _settle();

    final session = r.c.read(ringingControllerProvider)!;
    expect(session.alarm.id, 'a2');
    expect(session.ringingOsAlarmId, 2);
    expect(r.s.reconcileCalls, hasLength(2));
  });

  test('a newer nag takes over and stops the older one', () async {
    final r = await _rig();
    r.s.emitRinging([_ring(2, 'a2', minute: 7)]);
    await _settle();
    r.s.emitRinging([_ring(2, 'a2', minute: 7), _ring(3, 'a3', minute: 13)]);
    await _settle();

    expect(r.s.stopCalls, contains(2));
    expect(r.c.read(ringingControllerProvider)!.alarm.id, 'a3');
  });

  test('stopped outside the app ends the session', () async {
    final r = await _rig();
    r.s.emitRinging([_ring(2, 'a2', minute: 7)]);
    await _settle();
    r.s.emitRinging([]);
    await _settle();

    expect(r.c.read(ringingControllerProvider), isNull);
  });

  test('a ring for an unknown group is stopped, not presented', () async {
    final r = await _rig();
    r.s.emitRinging([_ring(9, 'a1', groupId: 'gone')]);
    await _settle();

    expect(r.s.stopCalls, contains(9));
    expect(r.c.read(ringingControllerProvider), isNull);
  });

  test('stopping a ringing snooze stops the snooze id', () async {
    final r = await _rig();
    r.s.emitRinging([_ring(-3, 'a2', minute: 12)]);
    await _settle();
    await r.c.read(ringingControllerProvider.notifier).stop();

    expect(r.s.stopCalls.last, -3);
  });

  test('a system event reconciles', () async {
    final r = await _rig();
    r.events.add('android.intent.action.TIMEZONE_CHANGED');
    await _settle();

    expect(r.s.reconcileCalls, hasLength(2));
  });

  test('auto-silence marks missed and silences the ringing alarm', () async {
    final r = await _rig();
    r.s.emitRinging([_ring(2, 'a2', minute: 7)]);
    await _settle();
    r.timer.fire();
    await _settle();

    expect(r.c.read(ringingControllerProvider)!.missed, isTrue);
    expect(r.s.stopCalls, contains(2));
  });

  test('an escalated last nag rings twice as long', () async {
    final r = await _rig(group: _group(escalate: true));
    r.s.emitRinging([_ring(3, 'a3', minute: 13)]);
    await _settle();

    expect(r.timer.lastDuration, const Duration(seconds: 120));
  });

  test('two nags released together: newest shows, survives the old one ending',
      () async {
    final r = await _rig();
    r.s.emitRinging([_ring(1, 'a1', minute: 0), _ring(2, 'a2', minute: 7)]);
    await _settle();
    expect(r.c.read(ringingControllerProvider)!.alarm.id, 'a2');
    expect(r.s.stopCalls, contains(1));

    // The older one is reported stopped; the newer one keeps ringing.
    r.s.emitRinging([_ring(2, 'a2', minute: 7)]);
    await _settle();

    final session = r.c.read(ringingControllerProvider);
    expect(session, isNotNull);
    expect(session!.isActive, isTrue);
    expect(session.ringingOsAlarmId, 2);
  });
}
