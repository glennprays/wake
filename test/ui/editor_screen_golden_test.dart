/// Golden test for the Group Editor screen.
///
/// Renders the editor with a 5-alarm weekday chain and Wake-proof = Math at
/// phone size (393×852) and compares to a baseline PNG under test/ui/goldens/.
///
/// **Font loading:** bundled OTF fonts are loaded via [FontLoader] in
/// [setUpAll] to show Clash Display and General Sans (not Ahem fallback).
///
/// **Generating baselines:**
///   flutter test --update-goldens test/ui/editor_screen_golden_test.dart
///
/// **Checking fidelity:**
///   flutter test test/ui/editor_screen_golden_test.dart
@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wake/data/alarm_repository.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/fake_alarm_scheduler.dart';
import 'package:wake/state/alarm_repository_provider.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/theme/app_theme.dart';
import 'package:wake/ui/editor/editor_screen.dart';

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

Future<({AlarmRepository repo, Directory dir})> _openRepo(String label) async {
  Directory dir;
  try {
    dir = await Directory.systemTemp.createTemp('wake_editor_golden_$label');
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

// ─── Data helper ─────────────────────────────────────────────────────────────

/// A 5-alarm weekday chain with Wake-proof = Math for the golden snapshot.
AlarmGroup _goldenGroup() {
  final now = DateTime.utc(2026, 1, 1);
  return AlarmGroup(
    id: 'g-golden',
    name: 'Weekday wake',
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
    dismissMode: DismissMode.wakeProof,
    wakeProofType: WakeProofType.math,
    createdAt: now,
    updatedAt: now,
  );
}

// ─── Widget wrapper ───────────────────────────────────────────────────────────

Widget _wrap({
  required AlarmRepository repo,
  required String groupId,
}) {
  return ProviderScope(
    overrides: [
      alarmRepositoryProvider.overrideWith((ref) async => repo),
      alarmSchedulerProvider.overrideWith((ref) => FakeAlarmScheduler()),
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
      home: EditorScreen(groupId: groupId),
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
    'golden: editor — 5-alarm weekday chain with Wake-proof=Math',
    (tester) async {
      late AlarmRepository repo;
      late Directory dir;

      // Hive I/O must run outside the fake-async zone.
      await tester.runAsync(() async {
        final result = await _openRepo('editor_wakeproof');
        repo = result.repo;
        dir = result.dir;
        await repo.upsert(_goldenGroup());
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
        _wrap(repo: repo, groupId: 'g-golden'),
      );

      // Five pumps let the Riverpod provider chain fully resolve.
      for (var i = 0; i < 5; i++) {
        await tester.pump();
      }

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/editor_wakeproof_weekday.png'),
      );
    },
  );
}
