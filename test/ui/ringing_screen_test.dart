/// Widget tests for the Dawn ringing screen.
///
/// Tests cover:
///   1. Position copy rendered correctly ("alarm 2 of 5 · next 06:13…").
///   2. STOP calls RingingController.stop().
///   3. SNOOZE calls RingingController.snooze() / scheduler.snooze().
///   4. "Stop all remaining" calls RingingController.stopAllRemaining().
///   5. Last alarm — "next" clause omitted from position copy.
///   6. Reduced-motion path renders without crash.
///
/// **Async model:** [testWidgets] runs in a fake-async zone. Riverpod async
/// providers (alarmSchedulerProvider) resolve in microtasks between pump()
/// calls. [FakeTimerFactory] pins the auto-silence timer so it never fires
/// mid-test. [InMemoryAlarmRepository] backs "stop all remaining", which goes
/// through GroupList.
///
/// Session is set by calling [RingingController.present] on the notifier
/// obtained via [ProviderScope.containerOf] after the widget tree is pumped.
library;

import 'package:flutter/material.dart';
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
import 'package:wake/theme/app_theme.dart';
import 'package:wake/ui/ringing/ringing_screen.dart';

import '../support/fake_timer_factory.dart';
import '../support/in_memory_alarm_repository.dart';

// ─── Fixtures ─────────────────────────────────────────────────────────────────

/// A 5-alarm group with alarms at 06:00, 06:07, 06:13, 06:20, 06:30.
AlarmGroup _testGroup() {
  final now = DateTime.utc(2026, 1, 1);
  return AlarmGroup(
    id: 'g1',
    name: 'Weekday wake',
    enabled: true,
    alarms: [
      Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0), // 06:00
      Alarm(id: 'a2', osAlarmId: 2, timeMinutes: 367, order: 1), // 06:07
      Alarm(id: 'a3', osAlarmId: 3, timeMinutes: 373, order: 2), // 06:13
      Alarm(id: 'a4', osAlarmId: 4, timeMinutes: 380, order: 3), // 06:20
      Alarm(id: 'a5', osAlarmId: 5, timeMinutes: 390, order: 4), // 06:30
    ],
    repeatDays: const {
      Weekday.monday,
      Weekday.tuesday,
      Weekday.wednesday,
      Weekday.thursday,
      Weekday.friday,
    },
    createdAt: now,
    updatedAt: now,
  );
}

// ─── Widget wrapper ───────────────────────────────────────────────────────────

/// Wraps [RingingScreen] in a [ProviderScope] with all dependencies doubled.
///
/// [reducedMotion] = true (default) disables animations so pump calls settle
/// immediately without waiting for animation ticks.
Widget _wrap(
  FakeAlarmScheduler scheduler,
  FakeTimerFactory fakeTimer, {
  bool reducedMotion = true,
}) {
  return ProviderScope(
    overrides: [
      // Pin the clock so the status-time display is deterministic.
      clockProvider.overrideWith(
        (ref) => () => DateTime.utc(2026, 1, 15, 6, 7),
      ),
      timerFactoryProvider.overrideWith((ref) => fakeTimer.call),
      // Override with synchronous FakeAlarmScheduler — Riverpod wraps it in
      // Future.value() automatically for FutureProvider overrides.
      alarmSchedulerProvider.overrideWith((ref) => scheduler),
      alarmRepositoryProvider.overrideWith(
        (ref) async => InMemoryAlarmRepository(),
      ),
      timezoneLocationProvider.overrideWith(
        (ref) => () => tz.getLocation('Etc/UTC'),
      ),
    ],
    child: MaterialApp(
      theme: buildWakeTheme(),
      darkTheme: buildWakeTheme(),
      themeMode: ThemeMode.dark,
      debugShowCheckedModeBanner: false,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(disableAnimations: reducedMotion),
        child: child!,
      ),
      home: const RingingScreen(),
    ),
  );
}

/// Pumps the ringing screen and calls [RingingController.present] so there is
/// an active session to render.
Future<void> _present(
  WidgetTester tester,
  FakeAlarmScheduler scheduler,
  FakeTimerFactory fakeTimer, {
  required AlarmGroup group,
  required String alarmId,
  bool reducedMotion = true,
}) async {
  await tester.pumpWidget(
    _wrap(scheduler, fakeTimer, reducedMotion: reducedMotion),
  );
  // Allow providers to initialise.
  for (var i = 0; i < 3; i++) {
    await tester.pump();
  }

  // Present via the container — no need to subclass the generated notifier.
  ProviderScope.containerOf(
    tester.element(find.byType(RingingScreen)),
  ).read(ringingControllerProvider.notifier).present(
    group: group,
    firingAlarmId: alarmId,
  );

  // Render the new session.
  for (var i = 0; i < 3; i++) {
    await tester.pump();
  }
}

// ─── Tests ────────────────────────────────────────────────────────────────────

void main() {
  setUpAll(tzdata.initializeTimeZones);
  // ── 1. Position copy ──────────────────────────────────────────────────────

  group('position copy', () {
    testWidgets('renders "alarm 2 of 5" for the second alarm', (tester) async {
      await _present(
        tester,
        FakeAlarmScheduler(),
        FakeTimerFactory(),
        group: _testGroup(),
        alarmId: 'a2',
      );

      expect(find.textContaining('alarm 2 of 5'), findsOneWidget);
    });

    testWidgets('renders next alarm time (06:13) for alarm 2 of 5',
        (tester) async {
      await _present(
        tester,
        FakeAlarmScheduler(),
        FakeTimerFactory(),
        group: _testGroup(),
        alarmId: 'a2',
      );

      // The "next 06:13 in 6 min" copy appears in the position row.
      expect(find.textContaining('06:13'), findsWidgets);
    });

    testWidgets('renders correct minute-gap "in 6 min" for alarm 2 → 3',
        (tester) async {
      await _present(
        tester,
        FakeAlarmScheduler(),
        FakeTimerFactory(),
        group: _testGroup(),
        alarmId: 'a2',
      );

      expect(find.textContaining('in 6 min'), findsOneWidget);
    });

    testWidgets('last alarm (a5) omits the "next" clause', (tester) async {
      await _present(
        tester,
        FakeAlarmScheduler(),
        FakeTimerFactory(),
        group: _testGroup(),
        alarmId: 'a5',
      );

      expect(find.textContaining('alarm 5 of 5'), findsOneWidget);
      // No "next …" or "… min" copy when there is no following alarm.
      expect(find.textContaining('next'), findsNothing);
      expect(find.textContaining(' min'), findsNothing);
    });
  });

  // ── 2. STOP button ────────────────────────────────────────────────────────

  group('STOP button', () {
    testWidgets('tapping STOP sets session to null', (tester) async {
      final scheduler = FakeAlarmScheduler();
      final fakeTimer = FakeTimerFactory();

      await _present(
        tester,
        scheduler,
        fakeTimer,
        group: _testGroup(),
        alarmId: 'a2',
      );

      final container = ProviderScope.containerOf(
        tester.element(find.byType(RingingScreen)),
      );
      expect(container.read(ringingControllerProvider), isNotNull);

      await tester.tap(find.text('STOP'));
      await tester.pump();

      expect(container.read(ringingControllerProvider), isNull);
    });

    testWidgets('tapping STOP does not call scheduler.stopAllRemaining',
        (tester) async {
      final scheduler = FakeAlarmScheduler();

      await _present(
        tester,
        scheduler,
        FakeTimerFactory(),
        group: _testGroup(),
        alarmId: 'a2',
      );

      await tester.tap(find.text('STOP'));
      await tester.pump();

      expect(scheduler.stopAllRemainingCalls, isEmpty);
    });
  });

  // ── 3. SNOOZE button ──────────────────────────────────────────────────────

  group('SNOOZE button', () {
    testWidgets('tapping SNOOZE 5 calls scheduler.snooze', (tester) async {
      final scheduler = FakeAlarmScheduler();

      await _present(
        tester,
        scheduler,
        FakeTimerFactory(),
        group: _testGroup(),
        alarmId: 'a2',
      );

      await tester.tap(find.text('SNOOZE 5'));
      // Drain the async snooze() call (FutureProvider + FakeAlarmScheduler).
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }

      expect(scheduler.snoozeCalls, hasLength(1));
      expect(scheduler.snoozeCalls.first.alarm.id, 'a2');
      expect(
        scheduler.snoozeCalls.first.duration,
        const Duration(minutes: 5),
      );
    });

    testWidgets('snooze label uses group.snoozeDuration in minutes',
        (tester) async {
      final group = _testGroup().copyWith(
        snoozeDuration: const Duration(minutes: 10),
      );

      await _present(
        tester,
        FakeAlarmScheduler(),
        FakeTimerFactory(),
        group: group,
        alarmId: 'a2',
      );

      expect(find.text('SNOOZE 10'), findsOneWidget);
    });
  });

  // ── 4. Stop all remaining ─────────────────────────────────────────────────

  group('"I\'m up — stop all remaining"', () {
    testWidgets('tapping the row calls scheduler.stopAllRemaining',
        (tester) async {
      final scheduler = FakeAlarmScheduler();

      await _present(
        tester,
        scheduler,
        FakeTimerFactory(),
        group: _testGroup(),
        alarmId: 'a2',
      );

      await tester.tap(find.textContaining("I'm up"));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }

      expect(scheduler.stopAllRemainingCalls, hasLength(1));
      expect(scheduler.stopAllRemainingCalls.first.id, 'g1');
    });

    testWidgets('remaining count = total - index + 1 (alarm 2 of 5 → 4)',
        (tester) async {
      await _present(
        tester,
        FakeAlarmScheduler(),
        FakeTimerFactory(),
        group: _testGroup(),
        alarmId: 'a2',
      );

      expect(find.textContaining('Stop all 4'), findsOneWidget);
    });

    testWidgets('"no more alarms today" caption is present', (tester) async {
      await _present(
        tester,
        FakeAlarmScheduler(),
        FakeTimerFactory(),
        group: _testGroup(),
        alarmId: 'a2',
      );

      expect(find.text('no more alarms today'), findsOneWidget);
    });
  });

  // ── 5. STOP caption ───────────────────────────────────────────────────────

  group('STOP caption', () {
    testWidgets('"still rings" caption visible when not the last alarm',
        (tester) async {
      await _present(
        tester,
        FakeAlarmScheduler(),
        FakeTimerFactory(),
        group: _testGroup(),
        alarmId: 'a2',
      );

      expect(find.textContaining('still rings'), findsOneWidget);
    });

    testWidgets('"still rings" caption hidden for the last alarm',
        (tester) async {
      await _present(
        tester,
        FakeAlarmScheduler(),
        FakeTimerFactory(),
        group: _testGroup(),
        alarmId: 'a5',
      );

      expect(find.textContaining('still rings'), findsNothing);
    });
  });

  // ── 6. Reduced-motion ─────────────────────────────────────────────────────

  group('reduced-motion path', () {
    testWidgets('renders without crash with disableAnimations=true',
        (tester) async {
      await _present(
        tester,
        FakeAlarmScheduler(),
        FakeTimerFactory(),
        group: _testGroup(),
        alarmId: 'a1',
        reducedMotion: true,
      );

      // Dawn content visible (color is content, not decoration — never hidden).
      expect(find.textContaining('alarm 1 of 5'), findsOneWidget);
      expect(find.text('STOP'), findsOneWidget);
    });
  });

  // ── 7. snoozeEnabled gating ───────────────────────────────────────────────

  group('snoozeEnabled gating', () {
    testWidgets(
        'snooze-disabled group hides SNOOZE button but keeps STOP and '
        '"stop all remaining"', (tester) async {
      final group = _testGroup().copyWith(snoozeEnabled: false);

      await _present(
        tester,
        FakeAlarmScheduler(),
        FakeTimerFactory(),
        group: group,
        alarmId: 'a2',
      );

      // SNOOZE must not appear at all when snoozeEnabled is false.
      expect(find.textContaining('SNOOZE'), findsNothing);

      // STOP still reachable.
      expect(find.text('STOP'), findsOneWidget);

      // "I'm up — stop all remaining" still reachable — user is never trapped.
      expect(find.textContaining("I'm up"), findsOneWidget);
    });

    testWidgets('snooze-enabled group (default) shows SNOOZE button',
        (tester) async {
      await _present(
        tester,
        FakeAlarmScheduler(),
        FakeTimerFactory(),
        group: _testGroup(), // snoozeEnabled defaults to true
        alarmId: 'a2',
      );

      expect(find.text('SNOOZE 5'), findsOneWidget);
    });
  });

  testWidgets('a named alarm shows its name while ringing', (tester) async {
    final base = _testGroup();
    final group = base.copyWith(
      alarms: [
        for (final a in base.alarms)
          a.id == 'a2' ? a.copyWith(label: 'Shower') : a,
      ],
    );
    await _present(
      tester,
      FakeAlarmScheduler(),
      FakeTimerFactory(),
      group: group,
      alarmId: 'a2',
    );

    expect(find.text('Shower'), findsOneWidget);
  });
}
