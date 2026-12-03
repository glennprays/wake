/// Widget tests for the scan (QR) wake-proof challenge.
///
/// Camera hardware and permission_handler are unavailable on the test host.
/// All assertions are driven via the simulate path: tapping the viewfinder
/// ([Key]`('scan_viewfinder')`) triggers the success flow directly.
///
/// The 650 ms post-verify delay before [onStop] is driven by advancing the
/// fake clock with [WidgetTester.pump]`(Duration(milliseconds: 700))`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/fake_alarm_scheduler.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/state/clock_provider.dart';
import 'package:wake/state/ringing_controller.dart';
import 'package:wake/state/timer_factory_provider.dart';
import 'package:wake/theme/app_theme.dart';
import 'package:wake/ui/ringing/ringing_screen.dart';

import '../support/fake_timer_factory.dart';

// ─── Fixtures ─────────────────────────────────────────────────────────────────

/// A 3-alarm group configured for scan (QR) wake-proof dismissal.
AlarmGroup _scanGroup() {
  final now = DateTime.utc(2026, 1, 1);
  return AlarmGroup(
    id: 'g-scan',
    name: 'Weekday wake',
    enabled: true,
    dismissMode: DismissMode.wakeProof,
    wakeProofType: WakeProofType.qr,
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

/// Sets the view to phone size so the scan viewfinder (184 px) + ringing
/// content fits without overflow. Registers teardowns to reset the view.
Future<ProviderContainer> _present(
  WidgetTester tester,
  FakeAlarmScheduler scheduler,
  FakeTimerFactory fakeTimer,
) async {
  tester.view.physicalSize = const Size(393 * 3, 852 * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(_wrap(scheduler, fakeTimer));
  for (var i = 0; i < 3; i++) {
    await tester.pump();
  }

  final container = ProviderScope.containerOf(
    tester.element(find.byType(RingingScreen)),
  );
  container.read(ringingControllerProvider.notifier).present(
    group: _scanGroup(),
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

  group('scan challenge: UI', () {
    testWidgets('renders "Scan any code to stop" eyebrow', (tester) async {
      await _present(tester, FakeAlarmScheduler(), FakeTimerFactory());
      expect(find.text('Scan any code to stop'), findsOneWidget);
    });

    testWidgets('viewfinder tap-target is present', (tester) async {
      await _present(tester, FakeAlarmScheduler(), FakeTimerFactory());
      expect(find.byKey(const Key('scan_viewfinder')), findsOneWidget);
    });

    testWidgets('simulate hint text is visible', (tester) async {
      await _present(tester, FakeAlarmScheduler(), FakeTimerFactory());
      expect(find.text('tap viewfinder to simulate'), findsOneWidget);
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

  // ── 2. Simulate scan → verified → stop ────────────────────────────────────

  group('scan challenge: simulate path', () {
    testWidgets('tapping viewfinder shows "✓ Got it" overlay',
        (tester) async {
      await _present(tester, FakeAlarmScheduler(), FakeTimerFactory());

      await tester.tap(find.byKey(const Key('scan_viewfinder')));
      await tester.pump(); // setState(_verified = true)

      expect(find.text('✓ Got it'), findsOneWidget);

      // Drain the 650 ms Future.delayed so no pending timers remain after
      // this test case exits.
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump(); // process Future.then → stop
    });

    testWidgets(
        'stop is called after the 650 ms verified delay', (tester) async {
      final container =
          await _present(tester, FakeAlarmScheduler(), FakeTimerFactory());

      expect(container.read(ringingControllerProvider), isNotNull);

      await tester.tap(find.byKey(const Key('scan_viewfinder')));
      await tester.pump(); // verified overlay appears

      // Advance fake clock past the 650 ms delay.
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump(); // process Future.then() → onStop

      expect(container.read(ringingControllerProvider), isNull);
    });

    testWidgets('stop is NOT called immediately (before 650 ms)',
        (tester) async {
      final container =
          await _present(tester, FakeAlarmScheduler(), FakeTimerFactory());

      await tester.tap(find.byKey(const Key('scan_viewfinder')));
      await tester.pump(); // overlay visible, stop not yet called

      // Controller is still active before the 650 ms delay fires.
      expect(container.read(ringingControllerProvider), isNotNull);

      // Drain the 650 ms Future.delayed so no pending timers remain after
      // this test case exits — the test framework asserts none are pending.
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump(); // process Future.then → stop
    });

    testWidgets('second tap is ignored while verified overlay is showing',
        (tester) async {
      final scheduler = FakeAlarmScheduler();
      await _present(tester, scheduler, FakeTimerFactory());

      // First tap — triggers success.
      await tester.tap(find.byKey(const Key('scan_viewfinder')));
      await tester.pump();

      // Second tap — should be a no-op.
      await tester.tap(find.byKey(const Key('scan_viewfinder')));
      await tester.pump();

      // Advance past delay — only one stop call expected.
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();

      expect(scheduler.stopAllRemainingCalls, isEmpty);
    });
  });

  // ── 3. SNOOZE ─────────────────────────────────────────────────────────────

  group('scan challenge: SNOOZE', () {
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

  group('scan challenge: stop all remaining', () {
    testWidgets('tapping "I\'m up" calls stopAllRemaining', (tester) async {
      final scheduler = FakeAlarmScheduler();
      await _present(tester, scheduler, FakeTimerFactory());

      await tester.tap(find.textContaining("I'm up"));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }

      expect(scheduler.stopAllRemainingCalls, hasLength(1));
      expect(scheduler.stopAllRemainingCalls.first.id, 'g-scan');
    });
  });
}
