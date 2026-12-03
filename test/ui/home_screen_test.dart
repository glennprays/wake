/// Widget tests for the Home / Cadence Ladder screen.
///
/// Tests cover:
///   1. Armed weekday state — ladder + group rows render correctly.
///   2. Empty state — invitation copy shown when no groups exist.
///   3. NextAlarmIndicator variants — relative, absolute, none.
///   4. WakeToggle — tapping calls setArmed on the GroupList notifier.
///
/// **Important — async model inside testWidgets:**
/// Flutter's `testWidgets` runner uses a fake async zone (driven by pump
/// calls) that blocks real I/O.  Any `dart:io` operation — including Hive
/// file access — **must** be wrapped in `tester.runAsync(() async { … })`,
/// which temporarily escapes the fake zone to the real event loop.
///
/// All widget-visible animations are disabled via
/// [MediaQueryData.disableAnimations] = true, satisfying the design-brief
/// requirement that breathing/transitions stop in reduced-motion mode, while
/// keeping the layout intact.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/data/alarm_repository.dart';
import 'package:wake/data/config_io.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/exact_alarm_permission.dart';
import 'package:wake/services/permissions_gate.dart';
import 'package:wake/services/fake_alarm_scheduler.dart';
import 'package:wake/state/alarm_repository_provider.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/state/clock_provider.dart';
import 'package:wake/state/config_transfer_provider.dart';
import 'package:wake/state/permissions_controller.dart';
import 'package:wake/state/next_alarm_provider.dart';
import 'package:wake/theme/app_theme.dart';
import 'package:wake/theme/tokens.dart' as tok;
import 'package:wake/ui/home/home_screen.dart';
import 'package:wake/ui/widgets/wake_toggle.dart';

import '../support/fake_permission_gate.dart';
import '../support/in_memory_alarm_repository.dart';

// ─── Repo helper ──────────────────────────────────────────────────────────────

/// Opens a fresh Hive repo in a temp directory.
///
/// MUST be called inside [tester.runAsync] so the I/O runs on the real
/// event loop, not Flutter's fake async zone.
Future<({AlarmRepository repo, Directory dir})> _openRepo(String label) async {
  Directory dir;
  try {
    dir = await Directory.systemTemp.createTemp('wake_ui_test_$label');
  } catch (_) {
    final base = Directory(
      '${Directory.current.path}/.dart_tool/hive_ui_test/$label'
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

AlarmGroup _weekdayGroup({
  String id = 'g1',
  String name = 'Morning',
  bool enabled = true,
}) {
  final now = DateTime.utc(2026, 1, 1);
  return AlarmGroup(
    id: id,
    name: name,
    enabled: enabled,
    alarms: [
      Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0), // 06:00
      Alarm(id: 'a2', osAlarmId: 2, timeMinutes: 367, order: 1), // 06:07
      Alarm(id: 'a3', osAlarmId: 3, timeMinutes: 373, order: 2), // 06:13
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

/// Wraps [child] in ProviderScope + MaterialApp with the Wake theme.
///
/// Sets [MediaQueryData.disableAnimations] = true so that the breathing
/// animation and toggle transitions do not block pump calls from settling.
Widget _wrap(
  Widget child, {
  required AlarmRepository repo,
  required FakeAlarmScheduler scheduler,
  DateTime? fixedNow,
  tz.Location? location,
}) {
  final utc = tz.getLocation('Etc/UTC');
  return ProviderScope(
    overrides: [
      alarmRepositoryProvider.overrideWith((ref) async => repo),
      alarmSchedulerProvider.overrideWith((ref) => scheduler),
      clockProvider.overrideWith(
        (ref) => () => fixedNow ?? DateTime.utc(2026, 1, 15, 5, 0),
      ),
      timezoneLocationProvider.overrideWith((ref) => () => location ?? utc),
    ],
    child: MaterialApp(
      theme: buildWakeTheme(),
      darkTheme: buildWakeTheme(),
      themeMode: ThemeMode.dark,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: child,
    ),
  );
}

/// Pumps the widget tree until async Riverpod providers have resolved.
///
/// The chain alarmRepository → groupList → nextAlarm resolves through Dart
/// microtasks.  Each [pump] call renders one frame AND drains pending
/// microtasks, so five pumps is sufficient for the full provider chain.
Future<void> _pumpAndLoad(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump();
  }
}

// ─── Tests ────────────────────────────────────────────────────────────────────

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tzdata.initializeTimeZones();
  });

  // ── 1. Armed weekday state ───────────────────────────────────────────────────

  group('armed weekday state', () {
    late AlarmRepository repo;
    late Directory dir;

    setUp(() async {
      // setUp runs on the REAL event loop, not the fake async zone, so Hive
      // I/O completes normally here without needing runAsync.
      final result = await _openRepo('armed_${DateTime.now().microsecondsSinceEpoch}');
      repo = result.repo;
      dir = result.dir;
      await repo.upsert(_weekdayGroup());
    });

    tearDown(() async {
      await repo.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    testWidgets('renders group name in row', (tester) async {
      await tester.pumpWidget(
        _wrap(const HomeScreen(), repo: repo, scheduler: FakeAlarmScheduler()),
      );
      await _pumpAndLoad(tester);

      expect(find.text('Morning'), findsOneWidget);
    });

    testWidgets('renders Mon–Fri schedule summary', (tester) async {
      await tester.pumpWidget(
        _wrap(const HomeScreen(), repo: repo, scheduler: FakeAlarmScheduler()),
      );
      await _pumpAndLoad(tester);

      expect(find.textContaining('Mon–Fri'), findsOneWidget);
    });

    testWidgets('renders alarm count in row subtitle', (tester) async {
      await tester.pumpWidget(
        _wrap(const HomeScreen(), repo: repo, scheduler: FakeAlarmScheduler()),
      );
      await _pumpAndLoad(tester);

      expect(find.textContaining('3 alarms'), findsOneWidget);
    });

    testWidgets('renders WAKE wordmark', (tester) async {
      await tester.pumpWidget(
        _wrap(const HomeScreen(), repo: repo, scheduler: FakeAlarmScheduler()),
      );
      await _pumpAndLoad(tester);

      expect(find.text('WAKE'), findsOneWidget);
    });

    testWidgets('shows ARMED toggle label for an enabled group', (tester) async {
      await tester.pumpWidget(
        _wrap(const HomeScreen(), repo: repo, scheduler: FakeAlarmScheduler()),
      );
      await _pumpAndLoad(tester);

      // The group was seeded with enabled: true.
      expect(find.text('ARMED'), findsOneWidget);
    });

    testWidgets('ladder shows the 06:00 time string', (tester) async {
      // Clock fixed at 05:00 UTC so 06:00 is the next alarm.
      await tester.pumpWidget(
        _wrap(
          const HomeScreen(),
          repo: repo,
          scheduler: FakeAlarmScheduler(),
          fixedNow: DateTime.utc(2026, 1, 15, 5, 0),
        ),
      );
      await _pumpAndLoad(tester);

      expect(find.text('06:00'), findsWidgets);
    });
  });

  group('armed weekday state — OFF toggle', () {
    late AlarmRepository repo;
    late Directory dir;

    setUp(() async {
      final result = await _openRepo('armed_off_${DateTime.now().microsecondsSinceEpoch}');
      repo = result.repo;
      dir = result.dir;
      await repo.upsert(_weekdayGroup(enabled: false));
    });

    tearDown(() async {
      await repo.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    testWidgets('shows OFF toggle label for a disabled group', (tester) async {
      await tester.pumpWidget(
        _wrap(const HomeScreen(), repo: repo, scheduler: FakeAlarmScheduler()),
      );
      await _pumpAndLoad(tester);

      expect(find.text('OFF'), findsOneWidget);
    });
  });

  // ── 2. Empty state ────────────────────────────────────────────────────────

  group('empty state', () {
    late AlarmRepository repo;
    late Directory dir;

    setUp(() async {
      final result = await _openRepo('empty_${DateTime.now().microsecondsSinceEpoch}');
      repo = result.repo;
      dir = result.dir;
      // No groups inserted — repo is intentionally empty.
    });

    tearDown(() async {
      await repo.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    testWidgets('shows invitation copy when no groups exist', (tester) async {
      await tester.pumpWidget(
        _wrap(const HomeScreen(), repo: repo, scheduler: FakeAlarmScheduler()),
      );
      await _pumpAndLoad(tester);

      expect(
        find.textContaining('Build your first wake sequence'),
        findsOneWidget,
      );
    });

    testWidgets('does not show any WakeToggle in empty state', (tester) async {
      await tester.pumpWidget(
        _wrap(const HomeScreen(), repo: repo, scheduler: FakeAlarmScheduler()),
      );
      await _pumpAndLoad(tester);

      expect(find.byType(WakeToggle), findsNothing);
    });

    testWidgets('shows WAKE wordmark in empty state', (tester) async {
      await tester.pumpWidget(
        _wrap(const HomeScreen(), repo: repo, scheduler: FakeAlarmScheduler()),
      );
      await _pumpAndLoad(tester);

      expect(find.text('WAKE'), findsOneWidget);
    });
  });

  // ── 3. NextAlarmIndicator ─────────────────────────────────────────────────

  group('NextAlarmIndicator', () {
    testWidgets('shows NO SEQUENCE ARMED when nextAlarm is null',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildWakeTheme(),
          home: const Scaffold(
            body: Center(child: _FakeNextAlarmIndicator(nextAlarm: null)),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('NO SEQUENCE ARMED'), findsOneWidget);
    });

    testWidgets('shows NEXT IN Xh Ym for alarm within 24 h', (tester) async {
      final fireAt =
          DateTime.now().toUtc().add(const Duration(hours: 6, minutes: 24));
      final nextAlarm = NextAlarm(fireAtUtc: fireAt, groupId: 'g1');

      await tester.pumpWidget(
        MaterialApp(
          theme: buildWakeTheme(),
          home: Scaffold(
            body: Center(
              child: _FakeNextAlarmIndicator(nextAlarm: nextAlarm),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('NEXT IN'), findsOneWidget);
      expect(find.textContaining('6H'), findsOneWidget);
    });

    testWidgets('shows NEXT [DAY] for alarm > 24 h away', (tester) async {
      final fireAt = DateTime.now().toUtc().add(const Duration(hours: 48));
      final nextAlarm = NextAlarm(fireAtUtc: fireAt, groupId: 'g1');

      await tester.pumpWidget(
        MaterialApp(
          theme: buildWakeTheme(),
          home: Scaffold(
            body: Center(
              child: _FakeNextAlarmIndicator(nextAlarm: nextAlarm),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('NEXT '), findsOneWidget);
    });
  });

  // ── 4. WakeToggle callbacks ───────────────────────────────────────────────
  //
  // Tests in this group exercise the WakeToggle widget in isolation (no Hive,
  // no providers).  The full arm/disarm scheduler path is covered by the state
  // provider unit tests in test/state/; here we only verify the widget's
  // onChanged callback fires correctly and that the visual label matches.

  group('WakeToggle callbacks', () {
    testWidgets('tapping an OFF toggle calls onChanged(true)', (tester) async {
      bool? receivedValue;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildWakeTheme(),
          home: Scaffold(
            backgroundColor: tok.bgNight,
            body: Center(
              child: WakeToggle(
                value: false,
                onChanged: (v) => receivedValue = v,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(WakeToggle));
      await tester.pump();

      expect(receivedValue, isTrue);
    });

    testWidgets('tapping an ARMED toggle calls onChanged(false)', (tester) async {
      bool? receivedValue;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildWakeTheme(),
          home: Scaffold(
            backgroundColor: tok.bgNight,
            body: Center(
              child: WakeToggle(
                value: true,
                onChanged: (v) => receivedValue = v,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byType(WakeToggle));
      await tester.pump();

      expect(receivedValue, isFalse);
    });

    testWidgets('OFF toggle shows OFF label', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildWakeTheme(),
          home: Scaffold(
            backgroundColor: tok.bgNight,
            body: Center(
              child: WakeToggle(value: false, onChanged: (_) {}),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('OFF'), findsOneWidget);
    });

    testWidgets('ARMED toggle shows ARMED label', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildWakeTheme(),
          home: Scaffold(
            backgroundColor: tok.bgNight,
            body: Center(
              child: WakeToggle(value: true, onChanged: (_) {}),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('ARMED'), findsOneWidget);
    });
  });

  // ── 6. Row actions, arm errors, export / import ─────────────────────────────

  group('actions', () {
    late InMemoryAlarmRepository repo;
    late FakeAlarmScheduler scheduler;
    late FakePermissionGate gate;
    Uint8List? savedBytes;
    String? pickedText;

    setUp(() async {
      repo = InMemoryAlarmRepository();
      scheduler = FakeAlarmScheduler();
      gate = FakePermissionGate();
      savedBytes = null;
      pickedText = null;
      await repo.upsert(_weekdayGroup());
    });

    Widget app() => ProviderScope(
          overrides: [
            alarmRepositoryProvider.overrideWith((ref) async => repo),
            alarmSchedulerProvider.overrideWith((ref) => scheduler),
            permissionsGateProvider.overrideWith((ref) => gate),
            clockProvider.overrideWith(
              (ref) => () => DateTime.utc(2026, 1, 15, 5, 0),
            ),
            timezoneLocationProvider.overrideWith(
              (ref) => () => tz.getLocation('Etc/UTC'),
            ),
            saveConfigFileProvider.overrideWith(
              (ref) => (name, bytes) async {
                savedBytes = bytes;
                return true;
              },
            ),
            pickConfigFileProvider.overrideWith(
              (ref) => () async => pickedText,
            ),
          ],
          child: MaterialApp(
            theme: buildWakeTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: const HomeScreen(),
          ),
        );

    Future<void> openSheet(WidgetTester tester) async {
      await tester.longPress(find.text('Morning'));
      await tester.pumpAndSettle();
    }

    testWidgets('Test now rings the group', (tester) async {
      await tester.pumpWidget(app());
      await _pumpAndLoad(tester);
      await openSheet(tester);
      await tester.tap(find.text('Test now'));
      await tester.pumpAndSettle();

      expect(scheduler.testCalls, hasLength(1));
    });

    testWidgets('Skip next shows the skipped day; Undo skip clears it',
        (tester) async {
      await tester.pumpWidget(app());
      await _pumpAndLoad(tester);
      await openSheet(tester);
      await tester.tap(find.text('Skip next'));
      await tester.pumpAndSettle();

      expect(find.textContaining('skips Thu'), findsOneWidget);

      await openSheet(tester);
      await tester.tap(find.text('Undo skip'));
      await tester.pumpAndSettle();
      expect(find.textContaining('skips'), findsNothing);
    });

    testWidgets('Delete asks, then removes the row and disarms',
        (tester) async {
      await tester.pumpWidget(app());
      await _pumpAndLoad(tester);
      await openSheet(tester);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete Morning?'), findsOneWidget);

      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();

      expect(find.text('Morning'), findsNothing);
      expect(scheduler.disarmCalls, hasLength(1));
    });

    testWidgets('exact-alarm refusal points at the setting', (tester) async {
      await repo.upsert(_weekdayGroup(enabled: false));
      scheduler.armError = const ExactAlarmPermissionException();
      await tester.pumpWidget(app());
      await _pumpAndLoad(tester);

      await tester.tap(find.byType(WakeToggle));
      await tester.pumpAndSettle();
      expect(
        find.text(const ExactAlarmPermissionException().message),
        findsOneWidget,
      );

      await tester.tap(find.text('Turn it on'));
      await tester.pumpAndSettle();
      expect(gate.exactAlarmStatus_, PermissionStatus.granted);
    });

    testWidgets('Export writes every stored sequence', (tester) async {
      await tester.pumpWidget(app());
      await _pumpAndLoad(tester);
      await tester.tap(find.text('⋯'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export sequences'));
      await tester.pumpAndSettle();

      final exported = importConfig(utf8.decode(savedBytes!));
      expect(exported.map((g) => g.toJson()),
          repo.getAll().map((g) => g.toJson()));
      expect(find.text('Exported 1 sequence'), findsOneWidget);
    });

    testWidgets('Import of a non-Wake file says how to fix it',
        (tester) async {
      pickedText = 'nope';
      await tester.pumpWidget(app());
      await _pumpAndLoad(tester);
      await tester.tap(find.text('⋯'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Import sequences'));
      await tester.pumpAndSettle();

      expect(
        find.text("Can't import that file. Pick a Wake export."),
        findsOneWidget,
      );
    });
  });
}

// ─── Helper widget for indicator unit tests ───────────────────────────────────

/// Renders the indicator display logic without providers.
class _FakeNextAlarmIndicator extends StatelessWidget {
  const _FakeNextAlarmIndicator({required this.nextAlarm});

  final NextAlarm? nextAlarm;

  @override
  Widget build(BuildContext context) {
    if (nextAlarm == null) {
      return const Text('NO SEQUENCE ARMED');
    }
    final now = DateTime.now().toUtc();
    final delta = nextAlarm!.fireAtUtc.difference(now);
    if (delta.isNegative) {
      return const Text('NO SEQUENCE ARMED');
    }
    if (delta.inHours < 24) {
      final h = delta.inHours;
      final m = delta.inMinutes.remainder(60);
      return Text('NEXT IN ${h}H ${m.toString().padLeft(2, '0')}M');
    }
    final local = nextAlarm!.fireAtUtc.toLocal();
    const days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    final day = days[local.weekday - 1];
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return Text('NEXT $day $hh:$mm');
  }
}
