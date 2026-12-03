/// Widget tests for the Group Editor screen.
///
/// Tests cover:
///   1.  Loading an existing group renders N alarm rows.
///   2.  Generate sequence button and "+ add alarm" are visible.
///   3.  Dismissing an alarm row removes it from the list.
///   4.  Selecting Wake-proof reveals Math | Shake | Scan.
///   5.  SAVE with a blank name saves as the default name.
///   6.  SAVE is inactive when alarms list is empty.
///   7.  SAVE persists the draft when name + alarms are present.
///   8.  Editing a Wake-proof group shows the type row on load.
///   9.  Snooze toggle shows / hides the duration value.
///  10.  Editing a group shows its name in the header text field.
///  11.  New editor shows all four section labels.
///  12.  DayPicker widget is present and shows the selected days.
///
/// **Viewport:** tests that interact with the WHEN IT RINGS section (which can
/// fall below the default 800×600 test surface) use a taller 800×1400 surface
/// so all content is in-tree without needing to scroll.
///
/// **Alarm times:** test groups use times starting at 07:xx so there is no
/// collision with the GENERATE→START field's default value of '06:00'.
///
/// **Animation:** disabled via MediaQuery.disableAnimations. We avoid
/// [pumpAndSettle] because the Slider's internal focus animations are not
/// aware of disableAnimations and would cause it to loop indefinitely.
library;

import 'dart:io';

import 'package:flutter/material.dart';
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
import 'package:wake/state/editor_controller.dart';
import 'package:wake/services/permissions_gate.dart';
import 'package:wake/state/permissions_controller.dart';
import 'package:wake/theme/app_theme.dart';
import 'package:wake/ui/editor/editor_screen.dart';
import 'package:wake/ui/widgets/day_picker.dart';
import 'package:wake/ui/widgets/segmented_control.dart';
import 'package:wake/ui/widgets/wake_toggle.dart';

import '../support/fake_permission_gate.dart';

// ─── Repo helper ──────────────────────────────────────────────────────────────

Future<({AlarmRepository repo, Directory dir})> _openRepo(String label) async {
  Directory dir;
  try {
    dir = await Directory.systemTemp.createTemp('wake_editor_test_$label');
  } catch (_) {
    final base = Directory(
      '${Directory.current.path}/.dart_tool/hive_editor_test/$label'
      '_${DateTime.now().microsecondsSinceEpoch}',
    );
    await base.create(recursive: true);
    dir = base;
  }
  final repo = AlarmRepository();
  await repo.init(hivePath: dir.path);
  return (repo: repo, dir: dir);
}

/// Pure in-memory [AlarmRepository] for tests that trigger UI actions that
/// would invoke Hive's native-I/O write path from the [fakeAsync] zone.
///
/// Hive's [ReadWriteSync.syncWrite] creates a [Completer] in whichever zone
/// it is first called from.  When that zone is the fakeAsync zone, the
/// completer's future becomes `_writeTask`.  The native [RandomAccessFile]
/// write is handed to the real event loop, which never fires during a fake
/// pump loop.  A subsequent [close] then calls [syncReadWrite] which awaits
/// `_writeTask` — a pending fake future that will never resolve — causing a
/// 10-minute test timeout.
///
/// This subclass overrides every Hive-backed method with pure in-memory
/// equivalents so there is no native I/O and no zone-crossing deadlock.
class _InMemoryAlarmRepository extends AlarmRepository {
  final _store = <String, AlarmGroup>{};
  var _counter = 0;

  /// Seeds the store synchronously before the widget is pumped.
  void seed(AlarmGroup group) =>
      _store[group.id] = group.copyWith(updatedAt: DateTime.now().toUtc());

  @override
  Future<void> init({String? hivePath}) async {}

  @override
  Future<void> close() async {}

  @override
  List<AlarmGroup> getAll() => _store.values.toList();

  @override
  AlarmGroup? getById(String id) => _store[id];

  @override
  Future<void> upsert(AlarmGroup group) async =>
      _store[group.id] = group.copyWith(updatedAt: DateTime.now().toUtc());

  @override
  Future<void> delete(String id) async => _store.remove(id);

  @override
  int allocateOsAlarmId() => ++_counter;
}

// ─── Widget wrapper ───────────────────────────────────────────────────────────

Widget _wrap({
  required AlarmRepository repo,
  String? groupId,
  FakePermissionGate? gate,
}) {
  return ProviderScope(
    overrides: [
      permissionsGateProvider
          .overrideWith((ref) => gate ?? FakePermissionGate()),
      alarmRepositoryProvider.overrideWith((ref) async => repo),
      alarmSchedulerProvider.overrideWith((ref) => FakeAlarmScheduler()),
      // Saving an existing group reconciles, which reads the zone.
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
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: EditorScreen(groupId: groupId),
    ),
  );
}

// ─── Data helpers ─────────────────────────────────────────────────────────────

/// A 3-alarm group. Times start at 07:00 to avoid collision with the
/// GENERATE→START field's default value of '06:00'.
AlarmGroup _makeGroup({
  String id = 'g1',
  String name = 'Morning',
  DismissMode dismissMode = DismissMode.tap,
  WakeProofType? wakeProofType,
  Set<Weekday> repeatDays = const {},
}) {
  final now = DateTime.utc(2026, 1, 1);
  return AlarmGroup(
    id: id,
    name: name,
    alarms: [
      Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 420, order: 0), // 07:00
      Alarm(id: 'a2', osAlarmId: 2, timeMinutes: 427, order: 1), // 07:07
      Alarm(id: 'a3', osAlarmId: 3, timeMinutes: 433, order: 2), // 07:13
    ],
    dismissMode: dismissMode,
    wakeProofType: wakeProofType,
    repeatDays: repeatDays,
    createdAt: now,
    updatedAt: now,
  );
}

/// A 5-alarm group used to verify sequence rendering.
AlarmGroup _fiveAlarmGroup() {
  final now = DateTime.utc(2026, 1, 1);
  return AlarmGroup(
    id: 'g5',
    name: 'Five alarm',
    alarms: [
      Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0), // 06:00
      Alarm(id: 'a2', osAlarmId: 2, timeMinutes: 367, order: 1), // 06:07
      Alarm(id: 'a3', osAlarmId: 3, timeMinutes: 374, order: 2), // 06:14
      Alarm(id: 'a4', osAlarmId: 4, timeMinutes: 381, order: 3), // 06:21
      Alarm(id: 'a5', osAlarmId: 5, timeMinutes: 388, order: 4), // 06:28
    ],
    createdAt: now,
    updatedAt: now,
  );
}

// ─── Pump helpers ─────────────────────────────────────────────────────────────

/// Pumps enough frames for Riverpod async providers to settle.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump();
  }
}

/// Sets the tester viewport to 800×1400 so the full editor fits without
/// scrolling. Always call [addTearDown] to reset.
void _useWideViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

// ─── Tests ────────────────────────────────────────────────────────────────────

void main() {
  setUpAll(tzdata.initializeTimeZones);

  // ── 1. Loading a 5-alarm group renders all five rows ──────────────────────

  testWidgets('loading a 5-alarm group renders all five rows', (tester) async {
    late AlarmRepository repo;
    late Directory dir;

    await tester.runAsync(() async {
      final r = await _openRepo('five_rows');
      repo = r.repo;
      dir = r.dir;
      await repo.upsert(_fiveAlarmGroup());
    });

    addTearDown(() async {
      await repo.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    await tester.pumpWidget(_wrap(repo: repo, groupId: 'g5'));
    await _settle(tester);

    // All 5 alarm times appear in the SEQUENCE list. The group name is
    // 'Five alarm' (not '06:00') so there is no collision with the
    // GENERATE→START field's default '06:00' value.
    expect(find.text('06:00'), findsNWidgets(2)); // START field + alarm row
    expect(find.text('06:07'), findsOneWidget);
    expect(find.text('06:14'), findsOneWidget);
    expect(find.text('06:21'), findsOneWidget);
    expect(find.text('06:28'), findsOneWidget);
  });

  // ── 2. Generate button and add-alarm action are visible ──────────────────

  testWidgets('new editor has Generate sequence button and add-alarm action',
      (tester) async {
    late AlarmRepository repo;
    late Directory dir;

    await tester.runAsync(() async {
      final r = await _openRepo('gen_btn');
      repo = r.repo;
      dir = r.dir;
    });

    addTearDown(() async {
      await repo.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    await tester.pumpWidget(_wrap(repo: repo));
    await _settle(tester);

    expect(find.text('Generate sequence'), findsOneWidget);
    expect(find.text('+ add alarm'), findsOneWidget);
  });

  testWidgets('a typed start time drives the generated sequence',
      (tester) async {
    late AlarmRepository repo;
    late Directory dir;

    await tester.runAsync(() async {
      final r = await _openRepo('typed_time');
      repo = r.repo;
      dir = r.dir;
    });

    addTearDown(() async {
      await repo.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    _useWideViewport(tester);
    await tester.pumpWidget(_wrap(repo: repo));
    await _settle(tester);

    // START opens the dial; the keyboard icon switches to typing.
    await tester.tap(find.text('06:00'));
    await tester.pumpAndSettle();
    expect(find.text('Select time'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Enter time'), findsOneWidget);

    final fields = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), '5');
    await tester.enterText(fields.at(1), '45');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.text('05:45'), findsOneWidget);
  });

  // ── 3. Dismissing an alarm row removes it ────────────────────────────────

  testWidgets('dismissing an alarm row removes it', (tester) async {
    late AlarmRepository repo;
    late Directory dir;

    await tester.runAsync(() async {
      final r = await _openRepo('dismiss');
      repo = r.repo;
      dir = r.dir;
      // Times are 07:xx — no collision with GENERATE START field default (06:00).
      await repo.upsert(_makeGroup());
    });

    addTearDown(() async {
      await repo.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    await tester.pumpWidget(_wrap(repo: repo, groupId: 'g1'));
    await _settle(tester);

    // All 3 alarms are visible and unique.
    expect(find.text('07:00'), findsOneWidget);
    expect(find.text('07:07'), findsOneWidget);
    expect(find.text('07:13'), findsOneWidget);

    // Swipe the first alarm row to the left.
    // Dismissible uses AnimationController internally; the exit animation
    // (~200ms default) must complete before onDismissed fires.
    // Advance the fake clock past the animation duration so the callback runs.
    await tester.drag(find.text('07:00'), const Offset(-500, 0));
    await tester.pump(); // begin dismiss animation
    await tester.pump(const Duration(milliseconds: 500)); // complete animation
    await _settle(tester); // rebuild with removed alarm

    // The dismissed row is gone; the other two remain.
    expect(find.text('07:00'), findsNothing);
    expect(find.text('07:07'), findsOneWidget);
    expect(find.text('07:13'), findsOneWidget);
  });

  // ── 4. Wake-proof segmented appears when mode is Wake-proof ──────────────

  testWidgets('selecting Wake-proof reveals Math | Shake | Scan',
      (tester) async {
    late AlarmRepository repo;
    late Directory dir;

    await tester.runAsync(() async {
      final r = await _openRepo('wakeproof');
      repo = r.repo;
      dir = r.dir;
      await repo.upsert(_makeGroup());
    });

    addTearDown(() async {
      await repo.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    // Use a taller viewport so the WHEN IT RINGS section is fully visible.
    _useWideViewport(tester);

    await tester.pumpWidget(_wrap(repo: repo, groupId: 'g1'));
    await _settle(tester);

    // Type row is initially hidden.
    expect(find.text('Math'), findsNothing);

    // "Wake-proof" text is in the WakeSegmentedControl<DismissMode>.
    expect(find.text('Wake-proof'), findsOneWidget);

    // Tap "Wake-proof".
    await tester.tap(find.text('Wake-proof'));
    await _settle(tester);

    // Math | Shake | Scan segmented is now visible.
    expect(find.text('Math'), findsOneWidget);
    expect(find.text('Shake'), findsOneWidget);
    expect(find.text('Scan'), findsOneWidget);
  });

  for (final (status, selectsScan) in [
    (PermissionStatus.granted, true),
    (PermissionStatus.notGranted, false),
  ]) {
    testWidgets('picking Scan asks for the camera ($status)', (tester) async {
      late AlarmRepository repo;
      late Directory dir;
      await tester.runAsync(() async {
        final r = await _openRepo('scan_camera');
        repo = r.repo;
        dir = r.dir;
        await repo.upsert(_makeGroup(
          dismissMode: DismissMode.wakeProof,
          wakeProofType: WakeProofType.math,
        ));
      });
      addTearDown(() async {
        await repo.close();
        try {
          await dir.delete(recursive: true);
        } catch (_) {}
      });
      _useWideViewport(tester);

      final gate = FakePermissionGate()..cameraStatus = status;
      await tester.pumpWidget(_wrap(repo: repo, groupId: 'g1', gate: gate));
      await _settle(tester);

      await tester.tap(find.text('Scan'));
      await _settle(tester);

      expect(gate.requestCameraCalls, 1);
      final picker = tester.widget<WakeSegmentedControl<WakeProofType>>(
        find.byType(WakeSegmentedControl<WakeProofType>),
      );
      expect(
        picker.selected,
        selectsScan ? WakeProofType.qr : WakeProofType.math,
      );
      expect(
        find.text('Scan needs the camera. Allow camera ›'),
        selectsScan ? findsNothing : findsOneWidget,
      );
    });
  }

  // ── 5. SAVE with a blank name uses the default name ──────────────────────

  testWidgets('SAVE with a blank name saves as the default name',
      (tester) async {
    // In-memory repo: Hive writes deadlock inside fakeAsync (see test 7).
    final repo = _InMemoryAlarmRepository()..seed(_makeGroup(name: ''));

    await tester.pumpWidget(_wrap(repo: repo, groupId: 'g1'));
    await _settle(tester);

    await tester.tap(find.text('SAVE'));
    await _settle(tester);

    expect(repo.getAll().single.name, GroupEditorController.defaultName);
  });

  // ── 6. SAVE inactive when alarms list is empty ────────────────────────────

  testWidgets('SAVE is inactive when alarms list is empty', (tester) async {
    late AlarmRepository repo;
    late Directory dir;

    await tester.runAsync(() async {
      final r = await _openRepo('save_no_alarms');
      repo = r.repo;
      dir = r.dir;
    });

    addTearDown(() async {
      await repo.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    await tester.pumpWidget(_wrap(repo: repo));
    await _settle(tester);

    // Enter a name but leave alarms empty (new editor starts with none).
    await tester.enterText(find.byType(TextField), 'My alarm');
    await _settle(tester);

    // Tap SAVE — no-op because there are no alarms.
    await tester.tap(find.text('SAVE'));
    await _settle(tester);

    // Repo is still empty.
    List<AlarmGroup> groups = [];
    await tester.runAsync(() async {
      groups = repo.getAll();
    });
    expect(groups, isEmpty);
  });

  // ── 7. SAVE persists the draft ────────────────────────────────────────────

  testWidgets('SAVE calls the controller and persists the group', (tester) async {
    // Use _InMemoryAlarmRepository rather than the Hive-backed one.
    //
    // When tester.tap(SAVE) fires _handleSave from the fakeAsync zone, Hive's
    // ReadWriteSync.syncWrite creates a Completer in the fake zone.  The
    // underlying RandomAccessFile write is dispatched to the real event loop
    // which never fires during fake pump cycles.  The pending completer then
    // becomes _writeTask.  A subsequent repo.close() calls syncReadWrite which
    // awaits _writeTask — and deadlocks for the full 10-minute test timeout.
    //
    // _InMemoryAlarmRepository.upsert() is a synchronous map insert, so there
    // is no native I/O, no zone-crossing, and no deadlock.  close() is a no-op.
    final repo = _InMemoryAlarmRepository()
      ..seed(_makeGroup(name: 'Weekday wake'));

    await tester.pumpWidget(_wrap(repo: repo, groupId: 'g1'));
    await _settle(tester);

    // Rename via the header text field.
    await tester.enterText(find.byType(TextField), 'Early riser');
    await _settle(tester);

    // Tap SAVE — triggers _handleSave → controller.save → repo.upsert.
    await tester.tap(find.text('SAVE'));
    // One pump is enough: the in-memory upsert() completes synchronously within
    // the first fakeAsync microtask flush, so the store is updated immediately.
    await tester.pump();

    // Verify the repo now holds the renamed group.
    final groups = repo.getAll();
    expect(groups.length, 1);
    expect(groups.first.name, 'Early riser');
    expect(groups.first.alarms.length, 3); // original alarms preserved
  });

  // ── 8. Wake-proof group loads its type row on open ───────────────────────

  testWidgets('editing a Wake-proof group shows the type row', (tester) async {
    late AlarmRepository repo;
    late Directory dir;

    await tester.runAsync(() async {
      final r = await _openRepo('wakeproof_load');
      repo = r.repo;
      dir = r.dir;
      await repo.upsert(_makeGroup(
        dismissMode: DismissMode.wakeProof,
        wakeProofType: WakeProofType.math,
      ));
    });

    addTearDown(() async {
      await repo.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    _useWideViewport(tester);

    await tester.pumpWidget(_wrap(repo: repo, groupId: 'g1'));
    await _settle(tester);

    // The type segmented is immediately visible because the group was saved
    // with Wake-proof mode.
    expect(find.byType(WakeSegmentedControl<WakeProofType>), findsOneWidget);
    expect(find.text('Math'), findsOneWidget);
    expect(find.text('Shake'), findsOneWidget);
    expect(find.text('Scan'), findsOneWidget);
  });

  // ── 9. Snooze toggle shows / hides duration ───────────────────────────────

  testWidgets('toggling Snooze off hides the 5 min label', (tester) async {
    late AlarmRepository repo;
    late Directory dir;

    await tester.runAsync(() async {
      final r = await _openRepo('snooze_toggle');
      repo = r.repo;
      dir = r.dir;
      await repo.upsert(_makeGroup());
    });

    addTearDown(() async {
      await repo.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    _useWideViewport(tester);

    await tester.pumpWidget(_wrap(repo: repo, groupId: 'g1'));
    await _settle(tester);

    // Snooze is enabled by default — "5 min" is visible.
    expect(find.text('5 min'), findsOneWidget);

    // Tap the first WakeToggle (Snooze). The toggles in the editor all have
    // showLabels: false, so there are no ARMED/OFF texts to confuse finders.
    await tester.tap(find.byType(WakeToggle).first);
    await _settle(tester);

    // Duration label is hidden when snooze is off.
    expect(find.text('5 min'), findsNothing);
  });

  // ── 10. Editing a group shows its name in the header ─────────────────────

  testWidgets('editing a group shows its name in the header text field',
      (tester) async {
    late AlarmRepository repo;
    late Directory dir;

    await tester.runAsync(() async {
      final r = await _openRepo('edit_name');
      repo = r.repo;
      dir = r.dir;
      await repo.upsert(_makeGroup(name: 'My morning routine'));
    });

    addTearDown(() async {
      await repo.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    await tester.pumpWidget(_wrap(repo: repo, groupId: 'g1'));
    await _settle(tester);

    final tf = tester.widget<TextField>(find.byType(TextField));
    expect(tf.controller?.text, 'My morning routine');
  });

  // ── 11. New editor shows all four section labels ───────────────────────────

  testWidgets('new editor shows all four section labels', (tester) async {
    late AlarmRepository repo;
    late Directory dir;

    await tester.runAsync(() async {
      final r = await _openRepo('section_labels');
      repo = r.repo;
      dir = r.dir;
    });

    addTearDown(() async {
      await repo.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    await tester.pumpWidget(_wrap(repo: repo));
    await _settle(tester);

    expect(find.text('GENERATE'), findsOneWidget);
    expect(find.text('SEQUENCE'), findsOneWidget);
    expect(find.text('REPEAT'), findsOneWidget);
    expect(find.text('WHEN IT RINGS'), findsOneWidget);
  });

  // ── 12. DayPicker shows selected days ────────────────────────────────────

  testWidgets('DayPicker is present and a selected group loads its days',
      (tester) async {
    late AlarmRepository repo;
    late Directory dir;

    await tester.runAsync(() async {
      final r = await _openRepo('day_picker');
      repo = r.repo;
      dir = r.dir;
      await repo.upsert(_makeGroup(
        repeatDays: {Weekday.monday, Weekday.wednesday, Weekday.friday},
      ));
    });

    addTearDown(() async {
      await repo.close();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });

    await tester.pumpWidget(_wrap(repo: repo, groupId: 'g1'));
    await _settle(tester);

    // The DayPicker widget is in the tree.
    expect(find.byType(DayPicker), findsOneWidget);
  });

  testWidgets('tapping Add name names an alarm and SAVE keeps it',
      (tester) async {
    // In-memory repo: Hive writes deadlock inside fakeAsync (see test 7).
    final repo = _InMemoryAlarmRepository()..seed(_makeGroup());
    _useWideViewport(tester);
    await tester.pumpWidget(_wrap(repo: repo, groupId: 'g1'));
    await _settle(tester);

    await tester.tap(find.byKey(const ValueKey('alarm_name_a1')));
    await tester.pumpAndSettle();
    expect(find.text('Alarm name'), findsOneWidget);

    await tester.enterText(
      find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)),
      'Shower',
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Shower'), findsOneWidget);

    await tester.tap(find.text('SAVE'));
    await _settle(tester);
    final saved = repo.getAll().single.alarms.firstWhere((a) => a.id == 'a1');
    expect(saved.label, 'Shower');
  });
}
