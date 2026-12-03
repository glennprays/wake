/// Golden test for the Dawn ringing screen.
///
/// Renders alarm 2 of 5 at phone size (393×852) and compares to
/// test/ui/goldens/ringing_dawn.png.
///
/// **Font loading:** bundled OTF fonts are loaded in [setUpAll] so the golden
/// shows Clash Display (firing time) and General Sans (body/buttons), not the
/// Ahem fallback boxes Flutter uses in tests by default.
///
/// **Animations pinned:** [MediaQueryData.disableAnimations] = true keeps the
/// sunrise and breathing at their rest values (fully visible / opacity 1.0),
/// and [FakeTimerFactory] prevents the auto-silence timer from firing.
///
/// **Generating baselines:**
///   flutter test --update-goldens test/ui/ringing_dawn_golden_test.dart
///
/// **Checking fidelity:**
///   flutter test test/ui/ringing_dawn_golden_test.dart
@Tags(['golden'])
library;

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

// ─── Data helper ──────────────────────────────────────────────────────────────

/// A 5-alarm weekday chain. Presenting alarm a2 (06:07) gives:
///   alarm 2 of 5 · next 06:13 in 6 min
///   stop all 4 remaining
AlarmGroup _goldenGroup() {
  final now = DateTime.utc(2026, 1, 1);
  return AlarmGroup(
    id: 'g-golden',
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

Widget _wrap({
  required FakeAlarmScheduler scheduler,
  required FakeTimerFactory fakeTimer,
}) {
  return ProviderScope(
    overrides: [
      // Fixed clock so the status-time display is deterministic.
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
      // Disable animations: sunrise stays fully visible and static;
      // breathing is off. Color is content — never hidden.
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: const RingingScreen(),
    ),
  );
}

// ─── Golden test ──────────────────────────────────────────────────────────────

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
  });

  // Phone-sized surface: 393×852 logical pixels at 3× density.
  const phoneSize = Size(393, 852);

  testWidgets(
    'golden: ringing dawn — alarm 2 of 5 (Weekday wake)',
    (tester) async {
      final fakeTimer = FakeTimerFactory();
      final scheduler = FakeAlarmScheduler();

      tester.view.physicalSize = phoneSize * 3;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_wrap(scheduler: scheduler, fakeTimer: fakeTimer));

      // Allow providers to initialise (keepAlive async chain).
      for (var i = 0; i < 3; i++) {
        await tester.pump();
      }

      // Present alarm a2 (06:07) → "alarm 2 of 5 · next 06:13 in 6 min".
      ProviderScope.containerOf(
        tester.element(find.byType(RingingScreen)),
      ).read(ringingControllerProvider.notifier).present(
        group: _goldenGroup(),
        firingAlarmId: 'a2',
      );

      // Settle the session state into the widget tree.
      for (var i = 0; i < 3; i++) {
        await tester.pump();
      }

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/ringing_dawn.png'),
      );
    },
  );
}
