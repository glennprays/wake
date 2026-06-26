/// Golden tests for the Home screen.
///
/// Renders two states at a phone-sized surface (393×852) and compares to
/// baseline PNGs under test/ui/goldens/.
///
/// **Font loading:** Bundled OTF fonts are loaded via [FontLoader] in
/// [setUpAll] so the goldens show the real Clash Display and General Sans
/// typefaces, not the Ahem fallback boxes Flutter uses in tests by default.
///
/// **Async model:** Hive I/O must be wrapped in [tester.runAsync] because
/// [testWidgets] runs in Flutter's fake async zone; real I/O does not
/// complete there without that escape hatch.
///
/// **Generating baselines:**
///   flutter test --update-goldens test/ui/home_screen_golden_test.dart
///
/// **Checking fidelity:**
///   flutter test test/ui/home_screen_golden_test.dart
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/data/alarm_repository.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/fake_alarm_scheduler.dart';
import 'package:wake/state/alarm_repository_provider.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/state/clock_provider.dart';
import 'package:wake/state/next_alarm_provider.dart';
import 'package:wake/theme/app_theme.dart';
import 'package:wake/ui/home/home_screen.dart';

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

// ─── Repo helper ──────────────────────────────────────────────────────────────

/// Opens a fresh Hive repo in a temp directory.
/// MUST be called inside [tester.runAsync].
Future<({AlarmRepository repo, Directory dir})> _openRepo(String label) async {
  Directory dir;
  try {
    dir = await Directory.systemTemp.createTemp('wake_golden_$label');
  } catch (_) {
    final base = Directory(
      '${Directory.current.path}/.dart_tool/hive_golden/$label'
      '_${DateTime.now().microsecondsSinceEpoch}',
    );
    await base.create(recursive: true);
    dir = base;
  }
  final repo = AlarmRepository();
  await repo.init(hivePath: dir.path);
  return (repo: repo, dir: dir);
}

// ─── Data helpers ─────────────────────────────────────────────────────────────

AlarmGroup _weekdayGroup() {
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

Widget _wrap(
  Widget child, {
  required AlarmRepository repo,
  required FakeAlarmScheduler scheduler,
  DateTime? fixedNow,
}) {
  final utc = tz.getLocation('Etc/UTC');
  return ProviderScope(
    overrides: [
      alarmRepositoryProvider.overrideWith((ref) async => repo),
      alarmSchedulerProvider.overrideWith((ref) => scheduler),
      clockProvider.overrideWith(
        (ref) => () => fixedNow ?? DateTime.utc(2026, 1, 15, 5, 0),
      ),
      timezoneLocationProvider.overrideWith((ref) => () => utc),
    ],
    child: MaterialApp(
      theme: buildWakeTheme(),
      darkTheme: buildWakeTheme(),
      themeMode: ThemeMode.dark,
      debugShowCheckedModeBanner: false,
      // Disable animations for deterministic golden snapshots.
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: child,
    ),
  );
}

// ─── Golden tests ─────────────────────────────────────────────────────────────

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tzdata.initializeTimeZones();
    await _loadFonts();
  });

  // Phone-sized surface: 393×852 logical pixels at 3× density.
  const phoneSize = Size(393, 852);

  testWidgets('golden: home — armed weekday with ladder', (tester) async {
    late AlarmRepository repo;
    late Directory dir;

    // Hive I/O escapes the fake async zone via runAsync.
    await tester.runAsync(() async {
      final result = await _openRepo('golden_armed');
      repo = result.repo;
      dir = result.dir;
      await repo.upsert(_weekdayGroup());
    });

    addTearDown(() async {
      await repo.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    tester.view.physicalSize = phoneSize * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrap(
        const HomeScreen(),
        repo: repo,
        scheduler: FakeAlarmScheduler(),
        fixedNow: DateTime.utc(2026, 1, 15, 5, 0),
      ),
    );

    // Five pumps let the Riverpod provider chain fully resolve.
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/home_armed_weekday.png'),
    );
  });

  testWidgets('golden: home — empty state (no groups)', (tester) async {
    late AlarmRepository repo;
    late Directory dir;

    await tester.runAsync(() async {
      final result = await _openRepo('golden_empty');
      repo = result.repo;
      dir = result.dir;
    });

    addTearDown(() async {
      await repo.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    tester.view.physicalSize = phoneSize * 3;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrap(const HomeScreen(), repo: repo, scheduler: FakeAlarmScheduler()),
    );
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/home_empty.png'),
    );
  });
}
