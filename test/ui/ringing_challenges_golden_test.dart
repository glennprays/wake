/// Golden tests for the three wake-proof challenge screens.
///
/// Each test renders the full [RingingScreen] at phone size (393×852 logical
/// pixels, 3× density) with the appropriate [AlarmGroup.wakeProofType], and
/// compares to a reference image in `test/ui/goldens/`.
///
/// **Font loading:** bundled OTF fonts are loaded in [setUpAll] so Clash Display
/// and General Sans appear instead of the Ahem fallback.
///
/// **Animations pinned:** [MediaQueryData.disableAnimations] = true keeps the
/// sunrise, breathing, and scanline at their rest values. [FakeTimerFactory]
/// prevents the auto-silence timer from firing.
///
/// **Math determinism:** [RingingScreen.mathChallengeRandom] = [Random](42)
/// pins the equation to a stable value across runs.
///
/// **Shake progress:** initial state (0 shakes, empty bar).
///
/// **Scan camera:** permission is never granted on the test host; the viewfinder
/// shows the dark placeholder with corner brackets.
///
/// **Generating baselines:**
///   flutter test --update-goldens test/ui/ringing_challenges_golden_test.dart
///
/// **Checking fidelity:**
///   flutter test test/ui/ringing_challenges_golden_test.dart
@Tags(['golden'])
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

// ─── Font loading ─────────────────────────────────────────────────────────────

Future<void> _loadFonts() async {
  final fontData = <String, List<String>>{
    'ClashDisplay': [
      'assets/fonts/ClashDisplay-Semibold.otf',
      'assets/fonts/ClashDisplay-Bold.otf',
    ],
    'GeneralSans': [
      'assets/fonts/GeneralSans-Regular.otf',
      'assets/fonts/GeneralSans-Medium.otf',
      'assets/fonts/GeneralSans-Semibold.otf',
    ],
  };

  for (final entry in fontData.entries) {
    final loader = FontLoader(entry.key);
    for (final path in entry.value) {
      loader.addFont(
        rootBundle.load(path).then((data) => data.buffer.asByteData()),
      );
    }
    await loader.load();
  }
}

// ─── Shared alarm group builder ───────────────────────────────────────────────

/// A 5-alarm weekday group with the specified [wakeProofType].
AlarmGroup _goldenGroup(WakeProofType type) {
  final now = DateTime.utc(2026, 1, 1);
  return AlarmGroup(
    id: 'g-golden-$type',
    name: 'Weekday wake',
    enabled: true,
    dismissMode: DismissMode.wakeProof,
    wakeProofType: type,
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

Widget _wrap({
  required FakeAlarmScheduler scheduler,
  required FakeTimerFactory fakeTimer,
  Random? mathRandom,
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
      // Disable animations: sunrise static, breathing off, scanline static.
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: RingingScreen(
        mathChallengeRandom: mathRandom,
        simulateChallenges: true,
      ),
    ),
  );
}

/// Pumps the screen and presents alarm a2 (06:07) for the given [group].
Future<void> _present(
  WidgetTester tester,
  FakeAlarmScheduler scheduler,
  FakeTimerFactory fakeTimer,
  AlarmGroup group, {
  Random? mathRandom,
}) async {
  await tester.pumpWidget(
    _wrap(scheduler: scheduler, fakeTimer: fakeTimer, mathRandom: mathRandom),
  );
  for (var i = 0; i < 3; i++) {
    await tester.pump();
  }

  ProviderScope.containerOf(
    tester.element(find.byType(RingingScreen)),
  ).read(ringingControllerProvider.notifier).present(
    group: group,
    firingAlarmId: 'a2',
  );

  for (var i = 0; i < 3; i++) {
    await tester.pump();
  }
}

// ─── Golden tests ─────────────────────────────────────────────────────────────

void main() {
  setUpAll(() async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();

    // When TestWidgetsFlutterBinding.ensureInitialized() is called explicitly
    // in setUpAll, the TestDefaultBinaryMessenger is active and cannot route
    // calls to real platform plugins. Stub the sensors_plus channels so
    // ShakeChallengeArea's accelerometer subscription does not throw
    // MissingPluginException or call FlutterError.reportError.
    final messenger = binding.defaultBinaryMessenger;

    // Stub the sensors_plus method channel (setAccelerationSamplingPeriod).
    messenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/sensors/method'),
      (call) async => null,
    );

    // Stub the accelerometer EventChannel so its onListen/onCancel handlers
    // receive a null reply (success) rather than throwing MissingPluginException
    // and calling FlutterError.reportError.
    messenger.setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/sensors/accelerometer'),
      MockStreamHandler.inline(
        onListen: (args, sink) {/* no events on test host */},
        onCancel: (args) {/* teardown is a no-op */},
      ),
    );
  });

  const phoneSize = Size(393, 852);

  // ── Math ──────────────────────────────────────────────────────────────────

  testWidgets(
    'golden: ringing math challenge — seed 42',
    (tester) async {
      tester.view.physicalSize = phoneSize * 3;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final scheduler = FakeAlarmScheduler();
      final fakeTimer = FakeTimerFactory();

      await _present(
        tester,
        scheduler,
        fakeTimer,
        _goldenGroup(WakeProofType.math),
        mathRandom: Random(42),
      );

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/ringing_math.png'),
      );
    },
  );

  // ── Shake ─────────────────────────────────────────────────────────────────

  testWidgets(
    'golden: ringing shake challenge — initial state (0 shakes)',
    (tester) async {
      tester.view.physicalSize = phoneSize * 3;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final scheduler = FakeAlarmScheduler();
      final fakeTimer = FakeTimerFactory();

      await _present(
        tester,
        scheduler,
        fakeTimer,
        _goldenGroup(WakeProofType.shake),
      );

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/ringing_shake.png'),
      );
    },
  );

  // ── Scan ──────────────────────────────────────────────────────────────────

  testWidgets(
    'golden: ringing scan challenge — no-camera state',
    (tester) async {
      tester.view.physicalSize = phoneSize * 3;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final scheduler = FakeAlarmScheduler();
      final fakeTimer = FakeTimerFactory();

      await _present(
        tester,
        scheduler,
        fakeTimer,
        _goldenGroup(WakeProofType.qr),
      );

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/ringing_scan.png'),
      );
    },
  );
}
