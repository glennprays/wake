/// Widget tests for the shake wake-proof challenge.
///
/// Sensor access ([accelerometerEventStream]) is unavailable on the host
/// test machine; all assertions are driven via the "tap to simulate motion"
/// affordance ([Key]`('shake_simulate')`).
///
/// One simulate tap = one qualifying shake (one above-threshold sample then one
/// re-arm sample). After [ShakeProgress.defaultRequiredShakes] taps the
/// challenge completes and the ringing controller state becomes null (stop).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/fake_alarm_scheduler.dart';
import 'package:wake/services/wake_challenges.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/state/clock_provider.dart';
import 'package:wake/state/ringing_controller.dart';
import 'package:wake/state/timer_factory_provider.dart';
import 'package:wake/theme/app_theme.dart';
import 'package:wake/ui/ringing/ringing_screen.dart';

import '../support/fake_timer_factory.dart';

// ─── Fixtures ─────────────────────────────────────────────────────────────────

/// A 3-alarm group configured for shake wake-proof dismissal.
AlarmGroup _shakeGroup() {
  final now = DateTime.utc(2026, 1, 1);
  return AlarmGroup(
    id: 'g-shake',
    name: 'Weekday wake',
    enabled: true,
    dismissMode: DismissMode.wakeProof,
    wakeProofType: WakeProofType.shake,
    alarms: [
      Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0),
      Alarm(id: 'a2', osAlarmId: 2, timeMinutes: 367, order: 1),
      Alarm(id: 'a3', osAlarmId: 3, timeMinutes: 373, order: 2),
    ],
    createdAt: now,
    updatedAt: now,
  );
}

// ─── Widget wrapper ───────────────────────────────────────────────────────────

Widget _wrap(FakeAlarmScheduler scheduler, FakeTimerFactory fakeTimer) {
  return ProviderScope(
    overrides: [
      clockProvider.overrideWith(
        (ref) => () => DateTime.utc(2026, 1, 15, 6, 7),
      ),
      timerFactoryProvider.overrideWith((ref) => fakeTimer.call),
      alarmSchedulerProvider.overrideWith((ref) => scheduler),
    ],
    child: MaterialApp(
      theme: buildWakeTheme(),
      darkTheme: buildWakeTheme(),
      themeMode: ThemeMode.dark,
      debugShowCheckedModeBanner: false,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: const RingingScreen(simulateChallenges: true),
    ),
  );
}

Future<ProviderContainer> _present(
  WidgetTester tester,
  FakeAlarmScheduler scheduler,
  FakeTimerFactory fakeTimer,
) async {
  await tester.pumpWidget(_wrap(scheduler, fakeTimer));
  for (var i = 0; i < 3; i++) {
    await tester.pump();
  }

  final container = ProviderScope.containerOf(
    tester.element(find.byType(RingingScreen)),
  );
  container.read(ringingControllerProvider.notifier).present(
    group: _shakeGroup(),
    firingAlarmId: 'a2',
  );

  for (var i = 0; i < 3; i++) {
    await tester.pump();
  }
  return container;
}

// ─── Tests ────────────────────────────────────────────────────────────────────

void main() {
  // ── 1. UI elements ────────────────────────────────────────────────────────

  group('shake challenge: UI', () {
    testWidgets('renders "Shake to stop" eyebrow', (tester) async {
      await _present(tester, FakeAlarmScheduler(), FakeTimerFactory());
      expect(find.text('Shake to stop'), findsOneWidget);
    });

    testWidgets('renders "Keep shaking" status copy initially',
        (tester) async {
      await _present(tester, FakeAlarmScheduler(), FakeTimerFactory());
      expect(find.text('Keep shaking'), findsOneWidget);
    });

    testWidgets('simulate-tap affordance is visible', (tester) async {
      await _present(tester, FakeAlarmScheduler(), FakeTimerFactory());
      expect(find.text('tap to simulate motion'), findsOneWidget);
    });

    testWidgets('SNOOZE N button is visible', (tester) async {
      await _present(tester, FakeAlarmScheduler(), FakeTimerFactory());
      expect(find.text('SNOOZE 5'), findsOneWidget);
    });

    testWidgets('"stop all remaining" row is visible', (tester) async {
      await _present(tester, FakeAlarmScheduler(), FakeTimerFactory());
      expect(find.textContaining("I'm up"), findsOneWidget);
    });
  });

  // ── 2. Simulate tap advances progress ─────────────────────────────────────

  group('shake challenge: simulate tap', () {
    testWidgets('one simulate tap does not yet call stop()', (tester) async {
      final container =
          await _present(tester, FakeAlarmScheduler(), FakeTimerFactory());

      await tester.tap(find.byKey(const Key('shake_simulate')));
      await tester.pump();

      // One shake is 10% progress — not complete yet.
      expect(container.read(ringingControllerProvider), isNotNull);
    });

    testWidgets(
        '${ShakeProgress.defaultRequiredShakes} simulate taps complete '
        'the challenge and call stop()', (tester) async {
      final container =
          await _present(tester, FakeAlarmScheduler(), FakeTimerFactory());

      for (var i = 0; i < ShakeProgress.defaultRequiredShakes; i++) {
        await tester.tap(find.byKey(const Key('shake_simulate')));
        await tester.pump();
      }

      expect(container.read(ringingControllerProvider), isNull);
    });

    testWidgets('completing shake does not call stopAllRemaining',
        (tester) async {
      final scheduler = FakeAlarmScheduler();
      await _present(tester, scheduler, FakeTimerFactory());

      for (var i = 0; i < ShakeProgress.defaultRequiredShakes; i++) {
        await tester.tap(find.byKey(const Key('shake_simulate')));
        await tester.pump();
      }

      expect(scheduler.stopAllRemainingCalls, isEmpty);
    });
  });

  // ── 3. SNOOZE ─────────────────────────────────────────────────────────────

  group('shake challenge: SNOOZE', () {
    testWidgets('tapping SNOOZE calls scheduler.snooze()', (tester) async {
      final scheduler = FakeAlarmScheduler();
      await _present(tester, scheduler, FakeTimerFactory());

      await tester.tap(find.text('SNOOZE 5'));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }

      expect(scheduler.snoozeCalls, hasLength(1));
      expect(scheduler.snoozeCalls.first.alarm.id, 'a2');
    });
  });

  // ── 4. Stop all remaining ─────────────────────────────────────────────────

  group('shake challenge: stop all remaining', () {
    testWidgets('tapping "I\'m up" calls stopAllRemaining', (tester) async {
      final scheduler = FakeAlarmScheduler();
      await _present(tester, scheduler, FakeTimerFactory());

      await tester.tap(find.textContaining("I'm up"));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }

      expect(scheduler.stopAllRemainingCalls, hasLength(1));
      expect(scheduler.stopAllRemainingCalls.first.id, 'g-shake');
    });
  });
}
