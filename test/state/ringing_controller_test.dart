/// Unit tests for [RingingController] — the ringing-session state.
///
/// Uses [FakeAlarmScheduler] + [FakeTimerFactory] so no OS/platform code runs.
/// All tests are synchronous host tests (no fakeAsync needed because the timer
/// is driven by [FakeTimerFactory.fire]).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/fake_alarm_scheduler.dart';
import 'package:wake/state/alarm_repository_provider.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/state/clock_provider.dart';
import 'package:wake/state/ringing_controller.dart';
import 'package:wake/state/timer_factory_provider.dart';

import '../support/fake_timer_factory.dart';
import '../support/in_memory_alarm_repository.dart';

// ─── Fixtures ─────────────────────────────────────────────────────────────────

final _now = DateTime.utc(2025, 1, 15, 6, 0);

/// Three alarms sorted 06:00 → 06:07 → 06:13.
final _alarm1 = Alarm(
  id: 'alarm1',
  osAlarmId: 1,
  timeMinutes: 360,
  order: 0,
);
final _alarm2 = Alarm(
  id: 'alarm2',
  osAlarmId: 2,
  timeMinutes: 367,
  order: 1,
);
final _alarm3 = Alarm(
  id: 'alarm3',
  osAlarmId: 3,
  timeMinutes: 373,
  order: 2,
);

final _group = AlarmGroup(
  id: 'group1',
  name: 'Morning wake',
  alarms: [_alarm1, _alarm2, _alarm3],
  createdAt: DateTime.utc(2025),
  updatedAt: DateTime.utc(2025),
  ringDuration: const Duration(seconds: 60),
  snoozeDuration: const Duration(minutes: 5),
);

// ─── Container factory ────────────────────────────────────────────────────────

typedef _Rig = ({
  ProviderContainer container,
  FakeAlarmScheduler scheduler,
  FakeTimerFactory timerFactory,
});

_Rig _makeRig() {
  final scheduler = FakeAlarmScheduler();
  final fakeTimer = FakeTimerFactory();
  final container = ProviderContainer(
    overrides: [
      alarmSchedulerProvider.overrideWith((ref) => scheduler),
      timerFactoryProvider.overrideWith((ref) => fakeTimer.call),
      clockProvider.overrideWith((ref) => () => _now),
      // stopAllRemaining goes through GroupList, which reads repo and zone.
      alarmRepositoryProvider.overrideWith(
        (ref) async => InMemoryAlarmRepository(),
      ),
      timezoneLocationProvider.overrideWith(
        (ref) => () => tz.getLocation('Etc/UTC'),
      ),
    ],
  );
  addTearDown(container.dispose);
  return (
    container: container,
    scheduler: scheduler,
    timerFactory: fakeTimer,
  );
}

// ─── Tests ────────────────────────────────────────────────────────────────────

void main() {
  setUpAll(tzdata.initializeTimeZones);

  group('RingingController', () {
    // ── present ──────────────────────────────────────────────────────────────

    group('present', () {
      test('session is null before any alarm is presented', () {
        final (:container, :scheduler, :timerFactory) = _makeRig();
        expect(container.read(ringingControllerProvider), isNull);
      });

      test('present sets session with correct group and alarm', () {
        final (:container, :scheduler, :timerFactory) = _makeRig();

        container
            .read(ringingControllerProvider.notifier)
            .present(group: _group, firingAlarmId: 'alarm1');

        final session = container.read(ringingControllerProvider);
        expect(session, isNotNull);
        expect(session!.alarm.id, 'alarm1');
        expect(session.group.id, 'group1');
      });

      test('present computes correct position for the first alarm', () {
        final (:container, :scheduler, :timerFactory) = _makeRig();

        container
            .read(ringingControllerProvider.notifier)
            .present(group: _group, firingAlarmId: 'alarm1');

        final pos = container.read(ringingControllerProvider)!.position;
        expect(pos.index1Based, 1);
        expect(pos.total, 3);
        expect(pos.nextAlarm?.id, 'alarm2');
      });

      test('present computes correct position for the last alarm', () {
        final (:container, :scheduler, :timerFactory) = _makeRig();

        container
            .read(ringingControllerProvider.notifier)
            .present(group: _group, firingAlarmId: 'alarm3');

        final pos = container.read(ringingControllerProvider)!.position;
        expect(pos.index1Based, 3);
        expect(pos.total, 3);
        expect(pos.nextAlarm, isNull);
      });

      test('present stamps startedAt from the injected clock', () {
        final (:container, :scheduler, :timerFactory) = _makeRig();

        container
            .read(ringingControllerProvider.notifier)
            .present(group: _group, firingAlarmId: 'alarm1');

        expect(
          container.read(ringingControllerProvider)!.startedAt,
          _now,
        );
      });

      test('present starts the auto-silence timer', () {
        final (:container, :scheduler, :timerFactory) = _makeRig();

        container
            .read(ringingControllerProvider.notifier)
            .present(group: _group, firingAlarmId: 'alarm1');

        expect(timerFactory.hasPendingTimer, isTrue);
      });

      test('present on a second alarm cancels the previous timer', () {
        final (:container, :scheduler, :timerFactory) = _makeRig();
        final notifier = container.read(ringingControllerProvider.notifier);

        notifier.present(group: _group, firingAlarmId: 'alarm1');
        // Schedule another alarm — the first timer must be cancelled.
        notifier.present(group: _group, firingAlarmId: 'alarm2');

        // The new timer is for alarm2 and is active.
        expect(timerFactory.hasPendingTimer, isTrue);
        final session = container.read(ringingControllerProvider);
        expect(session?.alarm.id, 'alarm2');
      });

      test('present with unknown alarm id throws ArgumentError', () {
        final (:container, :scheduler, :timerFactory) = _makeRig();

        expect(
          () => container
              .read(ringingControllerProvider.notifier)
              .present(group: _group, firingAlarmId: 'nobody'),
          throwsArgumentError,
        );
      });

      test('session starts with snoozed=false and missed=false', () {
        final (:container, :scheduler, :timerFactory) = _makeRig();

        container
            .read(ringingControllerProvider.notifier)
            .present(group: _group, firingAlarmId: 'alarm1');

        final session = container.read(ringingControllerProvider)!;
        expect(session.snoozed, isFalse);
        expect(session.missed, isFalse);
      });
    });

    // ── stop ─────────────────────────────────────────────────────────────────

    group('stop', () {
      test('stop clears the session', () async {
        final (:container, :scheduler, :timerFactory) = _makeRig();
        final notifier = container.read(ringingControllerProvider.notifier);

        notifier.present(group: _group, firingAlarmId: 'alarm1');
        await notifier.stop();

        expect(container.read(ringingControllerProvider), isNull);
      });

      test('stop silences the ringing alarm through the scheduler', () async {
        final (:container, :scheduler, :timerFactory) = _makeRig();
        final notifier = container.read(ringingControllerProvider.notifier);

        notifier.present(group: _group, firingAlarmId: 'alarm1');
        await notifier.stop();

        // The single-alarm silence targets the firing alarm's osAlarmId only.
        expect(scheduler.stopCalls, [_alarm1.osAlarmId]);
      });

      test('stop cancels the auto-silence timer', () async {
        final (:container, :scheduler, :timerFactory) = _makeRig();
        final notifier = container.read(ringingControllerProvider.notifier);

        notifier.present(group: _group, firingAlarmId: 'alarm1');
        await notifier.stop();

        expect(timerFactory.wasCancelled, isTrue);
      });

      test('stop does NOT call stopAllRemaining (chain untouched)', () async {
        final (:container, :scheduler, :timerFactory) = _makeRig();
        final notifier = container.read(ringingControllerProvider.notifier);

        notifier.present(group: _group, firingAlarmId: 'alarm1');
        await notifier.stop();

        expect(scheduler.stopAllRemainingCalls, isEmpty);
        expect(scheduler.disarmCalls, isEmpty);
      });

      test('stop is a no-op when no session is active', () async {
        final (:container, :scheduler, :timerFactory) = _makeRig();

        // Must not throw, and must not silence anything.
        await container.read(ringingControllerProvider.notifier).stop();

        expect(scheduler.stopCalls, isEmpty);
        expect(container.read(ringingControllerProvider), isNull);
      });
    });

    // ── snooze ────────────────────────────────────────────────────────────────

    group('snooze', () {
      test('snooze cancels the auto-silence timer so a snoozed alarm is '
          'not later marked missed', () async {
        final (:container, :scheduler, :timerFactory) = _makeRig();
        final notifier = container.read(ringingControllerProvider.notifier);

        notifier.present(group: _group, firingAlarmId: 'alarm1');
        await notifier.snooze();

        expect(timerFactory.wasCancelled, isTrue);
        // Firing the (cancelled) timer must not flip the session to missed.
        timerFactory.fire();
        expect(container.read(ringingControllerProvider)?.missed, isFalse);
        expect(container.read(ringingControllerProvider)?.snoozed, isTrue);
      });

      test('snooze calls scheduler.snooze with the session alarm and '
          'group snooze duration', () async {
        final (:container, :scheduler, :timerFactory) = _makeRig();
        final notifier = container.read(ringingControllerProvider.notifier);

        notifier.present(group: _group, firingAlarmId: 'alarm1');
        await notifier.snooze();

        expect(scheduler.snoozeCalls.length, 1);
        final call = scheduler.snoozeCalls.first;
        expect(call.alarm.id, 'alarm1');
        expect(call.group.id, 'group1');
        expect(call.duration, _group.snoozeDuration);
      });

      test('snooze silences the currently-ringing alarm before re-firing',
          () async {
        final (:container, :scheduler, :timerFactory) = _makeRig();
        final notifier = container.read(ringingControllerProvider.notifier);

        notifier.present(group: _group, firingAlarmId: 'alarm1');
        await notifier.snooze();

        // The chain alarm is silenced so its FGS audio stops under the snooze.
        expect(scheduler.stopCalls, [_alarm1.osAlarmId]);
      });

      test('snooze flips snoozed=true on the session', () async {
        final (:container, :scheduler, :timerFactory) = _makeRig();
        final notifier = container.read(ringingControllerProvider.notifier);

        notifier.present(group: _group, firingAlarmId: 'alarm1');
        await notifier.snooze();

        expect(container.read(ringingControllerProvider)?.snoozed, isTrue);
      });

      test('snooze leaves session active (chain keeps running)', () async {
        final (:container, :scheduler, :timerFactory) = _makeRig();
        final notifier = container.read(ringingControllerProvider.notifier);

        notifier.present(group: _group, firingAlarmId: 'alarm1');
        await notifier.snooze();

        expect(container.read(ringingControllerProvider), isNotNull);
        expect(scheduler.stopAllRemainingCalls, isEmpty);
      });

      test('snooze is a no-op when no session is active', () async {
        final (:container, :scheduler, :timerFactory) = _makeRig();

        await container.read(ringingControllerProvider.notifier).snooze();

        expect(scheduler.snoozeCalls, isEmpty);
        expect(container.read(ringingControllerProvider), isNull);
      });
    });

    // ── stopAllRemaining ──────────────────────────────────────────────────────

    group('stopAllRemaining', () {
      test('stopAllRemaining calls scheduler.stopAllRemaining', () async {
        final (:container, :scheduler, :timerFactory) = _makeRig();
        final notifier = container.read(ringingControllerProvider.notifier);

        notifier.present(group: _group, firingAlarmId: 'alarm2');
        await notifier.stopAllRemaining();

        expect(scheduler.stopAllRemainingCalls.length, 1);
        expect(scheduler.stopAllRemainingCalls.first.id, 'group1');
      });

      test('stopAllRemaining clears the session', () async {
        final (:container, :scheduler, :timerFactory) = _makeRig();
        final notifier = container.read(ringingControllerProvider.notifier);

        notifier.present(group: _group, firingAlarmId: 'alarm1');
        await notifier.stopAllRemaining();

        expect(container.read(ringingControllerProvider), isNull);
      });

      test('stopAllRemaining cancels the auto-silence timer', () async {
        final (:container, :scheduler, :timerFactory) = _makeRig();
        final notifier = container.read(ringingControllerProvider.notifier);

        notifier.present(group: _group, firingAlarmId: 'alarm1');
        await notifier.stopAllRemaining();

        expect(timerFactory.wasCancelled, isTrue);
      });

      test('stopAllRemaining is a no-op when no session is active', () async {
        final (:container, :scheduler, :timerFactory) = _makeRig();

        await container
            .read(ringingControllerProvider.notifier)
            .stopAllRemaining();

        expect(scheduler.stopAllRemainingCalls, isEmpty);
      });
    });

    // ── auto-silence ──────────────────────────────────────────────────────────

    group('auto-silence (ringDuration timer)', () {
      test('timer fires → session is marked missed=true', () {
        final (:container, :scheduler, :timerFactory) = _makeRig();

        container
            .read(ringingControllerProvider.notifier)
            .present(group: _group, firingAlarmId: 'alarm1');

        expect(container.read(ringingControllerProvider)?.missed, isFalse);
        timerFactory.fire();
        expect(container.read(ringingControllerProvider)?.missed, isTrue);
      });

      test('timer fires → does NOT call stopAllRemaining (chain untouched)',
          () {
        final (:container, :scheduler, :timerFactory) = _makeRig();

        container
            .read(ringingControllerProvider.notifier)
            .present(group: _group, firingAlarmId: 'alarm1');

        timerFactory.fire();

        expect(scheduler.stopAllRemainingCalls, isEmpty);
        expect(scheduler.disarmCalls, isEmpty);
      });

      test('timer fires → does NOT cancel the chain (disarm not called)', () {
        final (:container, :scheduler, :timerFactory) = _makeRig();

        container
            .read(ringingControllerProvider.notifier)
            .present(group: _group, firingAlarmId: 'alarm1');

        timerFactory.fire();

        expect(scheduler.disarmCalls, isEmpty);
      });

      test('stop after auto-silence clears the missed session', () async {
        final (:container, :scheduler, :timerFactory) = _makeRig();
        final notifier = container.read(ringingControllerProvider.notifier);

        notifier.present(group: _group, firingAlarmId: 'alarm1');
        timerFactory.fire(); // marks missed
        await notifier.stop(); // explicit dismiss clears session

        expect(container.read(ringingControllerProvider), isNull);
      });
    });
  });

  test('a double tap on SNOOZE snoozes once', () async {
    final (:container, :scheduler, :timerFactory) = _makeRig();
    final notifier = container.read(ringingControllerProvider.notifier);
    notifier.present(group: _group, firingAlarmId: 'alarm1');

    await Future.wait([notifier.snooze(), notifier.snooze()]);

    expect(scheduler.snoozeCalls, hasLength(1));
  });
}
