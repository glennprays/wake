/// Widget tests for the math wake-proof challenge.
///
/// Tests run through the full [RingingScreen] stack so the alarm-controller
/// contract (stop / snooze / stop-all) is exercised end-to-end, matching the
/// pattern in [ringing_screen_test.dart].
///
/// The math equation is pinned deterministically by passing a seeded [Random]
/// via [RingingScreen.mathChallengeRandom] so keypad-entry assertions are
/// stable across runs.
///
/// Sensor/camera dependencies: none — this challenge is arithmetic only.
library;

import 'dart:math';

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

const _seed = 42;

/// The challenge produced by [Random]([_seed]) — used to compute expected
/// digits without storing the answer literally in the test.
MathChallenge get _seededChallenge => generateMathChallenge(Random(_seed));

/// A 3-alarm group configured for math wake-proof dismissal.
AlarmGroup _mathGroup() {
  final now = DateTime.utc(2026, 1, 1);
  return AlarmGroup(
    id: 'g-math',
    name: 'Weekday wake',
    enabled: true,
    dismissMode: DismissMode.wakeProof,
    wakeProofType: WakeProofType.math,
    alarms: [
      Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0), // 06:00
      Alarm(id: 'a2', osAlarmId: 2, timeMinutes: 367, order: 1), // 06:07
      Alarm(id: 'a3', osAlarmId: 3, timeMinutes: 373, order: 2), // 06:13
    ],
    createdAt: now,
    updatedAt: now,
  );
}

// ─── Widget wrapper ───────────────────────────────────────────────────────────

Widget _wrap(
  FakeAlarmScheduler scheduler,
  FakeTimerFactory fakeTimer, {
  bool reducedMotion = true,
  int seed = _seed,
}) {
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
        data: MediaQuery.of(ctx).copyWith(disableAnimations: reducedMotion),
        child: child!,
      ),
      home: RingingScreen(mathChallengeRandom: Random(seed)),
    ),
  );
}

/// Pumps the screen and calls [RingingController.present] with the math group.
///
/// Sets the view to phone size (393×852 @ 3×) so the math keypad + ringing
/// content fits without overflow. Registers teardowns to reset the view.
Future<ProviderContainer> _present(
  WidgetTester tester,
  FakeAlarmScheduler scheduler,
  FakeTimerFactory fakeTimer, {
  int seed = _seed,
}) async {
  tester.view.physicalSize = const Size(393 * 3, 852 * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(_wrap(scheduler, fakeTimer, seed: seed));
  for (var i = 0; i < 3; i++) {
    await tester.pump();
  }

  final container = ProviderScope.containerOf(
    tester.element(find.byType(RingingScreen)),
  );
  container.read(ringingControllerProvider.notifier).present(
    group: _mathGroup(),
    firingAlarmId: 'a2',
  );

  for (var i = 0; i < 3; i++) {
    await tester.pump();
  }
  return container;
}

/// Taps the correct answer digits on the math keypad for the given [seed].
Future<void> _tapCorrectAnswer(WidgetTester tester, {int seed = _seed}) async {
  final answer = generateMathChallenge(Random(seed)).answer.toString();
  for (final ch in answer.split('')) {
    await tester.tap(find.byKey(ValueKey('math_key_$ch')));
    await tester.pump();
  }
}

// ─── Tests ────────────────────────────────────────────────────────────────────

void main() {
  // ── 1. UI elements ────────────────────────────────────────────────────────

  group('math challenge: UI', () {
    testWidgets('renders "Solve to stop" eyebrow', (tester) async {
      await _present(tester, FakeAlarmScheduler(), FakeTimerFactory());
      expect(find.text('Solve to stop'), findsOneWidget);
    });

    testWidgets('renders the arithmetic prompt from the seeded challenge',
        (tester) async {
      await _present(tester, FakeAlarmScheduler(), FakeTimerFactory());
      final prompt = _seededChallenge.prompt;
      expect(find.text(prompt), findsOneWidget);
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

  // ── 2. Correct answer → stop() ────────────────────────────────────────────

  group('math challenge: correct answer', () {
    testWidgets('entering the correct answer sets session to null',
        (tester) async {
      final container = await _present(
        tester,
        FakeAlarmScheduler(),
        FakeTimerFactory(),
      );

      expect(container.read(ringingControllerProvider), isNotNull);

      await _tapCorrectAnswer(tester);
      await tester.pump();

      expect(container.read(ringingControllerProvider), isNull);
    });

    testWidgets('correct answer does not call stopAllRemaining',
        (tester) async {
      final scheduler = FakeAlarmScheduler();
      await _present(tester, scheduler, FakeTimerFactory());

      await _tapCorrectAnswer(tester);
      await tester.pump();

      expect(scheduler.stopAllRemainingCalls, isEmpty);
    });
  });

  // ── 3. Wrong answer → no stop ─────────────────────────────────────────────

  group('math challenge: wrong answer', () {
    testWidgets('entering wrong answer does not call stop()', (tester) async {
      final container = await _present(
        tester,
        FakeAlarmScheduler(),
        FakeTimerFactory(),
      );

      final answerLen = _seededChallenge.answer.toString().length;

      // Enter 0 repeated answerLen times — always wrong (all answers > 0).
      for (var i = 0; i < answerLen; i++) {
        await tester.tap(find.byKey(const ValueKey('math_key_0')));
        await tester.pump();
      }

      expect(container.read(ringingControllerProvider), isNotNull);
    });
  });

  // ── 4. SNOOZE ─────────────────────────────────────────────────────────────

  group('math challenge: SNOOZE', () {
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

  // ── 5. Stop all remaining ─────────────────────────────────────────────────

  group('math challenge: stop all remaining', () {
    testWidgets('tapping "I\'m up" calls stopAllRemaining', (tester) async {
      final scheduler = FakeAlarmScheduler();
      await _present(tester, scheduler, FakeTimerFactory());

      // The ringing screen scrolls when the math challenge is taller than the
      // viewport — scroll the "I'm up" row into view before tapping.
      await tester.ensureVisible(find.textContaining("I'm up"));
      await tester.pumpAndSettle();

      await tester.tap(find.textContaining("I'm up"));
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }

      expect(scheduler.stopAllRemainingCalls, hasLength(1));
      expect(scheduler.stopAllRemainingCalls.first.id, 'g-math');
    });
  });

  // ── Regression: a partial answer never closes the screen ──────────────────

  testWidgets('typing the first digit of a two-digit answer keeps it open',
      (tester) async {
    // Seed 178 generates "40 - 28 =", answer 12.
    const seed = 178;
    expect(generateMathChallenge(Random(seed)).answer, 12);
    final scheduler = FakeAlarmScheduler();
    final container = await _present(tester, scheduler, FakeTimerFactory(),
        seed: seed);

    await tester.tap(find.byKey(const ValueKey('math_key_1')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(container.read(ringingControllerProvider), isNotNull);
    expect(scheduler.stopCalls, isEmpty);
    expect(find.text('40 - 28 ='), findsOneWidget);
    expect(find.text('1'), findsWidgets);
  });

  testWidgets('a wrong full answer clears and the right one still stops',
      (tester) async {
    const seed = 178; // "40 - 28 =", answer 12
    final scheduler = FakeAlarmScheduler();
    final container = await _present(tester, scheduler, FakeTimerFactory(),
        seed: seed);

    for (final k in ['1', '3']) {
      await tester.tap(find.byKey(ValueKey('math_key_$k')));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 500));
    expect(container.read(ringingControllerProvider), isNotNull);
    expect(scheduler.stopCalls, isEmpty);

    for (final k in ['1', '2']) {
      await tester.tap(find.byKey(ValueKey('math_key_$k')));
      await tester.pump();
    }
    await tester.pump();
    expect(scheduler.stopCalls, hasLength(1));
  });
}
