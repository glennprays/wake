/// Unit tests for [GroupEditorController] — the state behind the
/// create/edit group flow.
///
/// Uses a real [AlarmRepository] against a temp Hive directory and a
/// [FakeAlarmScheduler] so no OS/platform APIs are touched.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wake/data/alarm_repository.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/fake_alarm_scheduler.dart';
import 'package:wake/state/alarm_repository_provider.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/state/editor_controller.dart';
import 'package:wake/state/group_list_provider.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/state/clock_provider.dart';

// ─── Helpers ──────────────────────────────────────────────────────────────────

Future<AlarmRepository> _openRepo(String label) async {
  Directory dir;
  try {
    dir = await Directory.systemTemp.createTemp('hive_editor_test_$label');
  } catch (_) {
    final base = Directory(
      '${Directory.current.path}/.dart_tool/hive_test/editor_$label'
      '_${DateTime.now().microsecondsSinceEpoch}',
    );
    await base.create(recursive: true);
    dir = base;
  }
  final repo = AlarmRepository();
  await repo.init(hivePath: dir.path);
  addTearDown(() async {
    await repo.close();
    await dir.delete(recursive: true);
  });
  return repo;
}

ProviderContainer _makeContainer({
  required AlarmRepository repo,
  required FakeAlarmScheduler scheduler,
}) {
  final container = ProviderContainer(
    overrides: [
      alarmRepositoryProvider.overrideWith((ref) async => repo),
      alarmSchedulerProvider.overrideWith((ref) => scheduler),
      // Saving an existing group reconciles, which reads the zone.
      timezoneLocationProvider.overrideWith(
        (ref) => () => tz.getLocation('Etc/UTC'),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Reads the editor controller and waits for it to finish loading.
Future<GroupEditorController> _loadEditor(
  ProviderContainer container, {
  String? groupId,
}) async {
  await container.read(groupEditorControllerProvider(groupId: groupId).future);
  return container.read(groupEditorControllerProvider(groupId: groupId).notifier);
}

/// Returns the current draft from the editor.
AlarmGroup _draft(ProviderContainer container, {String? groupId}) {
  return container.read(
    groupEditorControllerProvider(groupId: groupId),
  ).requireValue;
}

/// Builds a minimal persisted group and returns it.
Future<AlarmGroup> _persistGroup(
  ProviderContainer container, {
  required String id,
  required String name,
  int timeMinutes = 360,
}) async {
  await container.read(groupListProvider.future);
  final now = DateTime.utc(2026, 1, 1);
  final group = AlarmGroup(
    id: id,
    name: name,
    alarms: [
      Alarm(id: 'a-$id', osAlarmId: 0, timeMinutes: timeMinutes, order: 0),
    ],
    createdAt: now,
    updatedAt: now,
  );
  await container.read(groupListProvider.notifier).addGroup(group);
  final groups = await container.read(groupListProvider.future);
  return groups.firstWhere((g) => g.id == id);
}

// ─── Tests ────────────────────────────────────────────────────────────────────

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    tzdata.initializeTimeZones();
  });

  // ─── New group defaults ───────────────────────────────────────────────────

  group('new group defaults', () {
    test('starts with an empty name', () async {
      final repo = await _openRepo('defaults_name');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());

      final editor = await _loadEditor(container);
      expect(editor.draft.name, isEmpty);
    });

    test('starts with no alarms', () async {
      final repo = await _openRepo('defaults_alarms');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());

      final editor = await _loadEditor(container);
      expect(editor.draft.alarms, isEmpty);
    });

    test('starts as a one-shot (empty repeatDays)', () async {
      final repo = await _openRepo('defaults_repeat');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());

      final editor = await _loadEditor(container);
      expect(editor.draft.repeatDays, isEmpty);
    });

    test('starts with dismissMode tap', () async {
      final repo = await _openRepo('defaults_dismiss');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());

      final editor = await _loadEditor(container);
      expect(editor.draft.dismissMode, DismissMode.tap);
    });

    test('starts with a non-null id', () async {
      final repo = await _openRepo('defaults_id');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());

      final editor = await _loadEditor(container);
      expect(editor.draft.id, isNotEmpty);
    });
  });

  // ─── Load existing group ─────────────────────────────────────────────────

  group('load existing group', () {
    test('loads the group matching the given id', () async {
      final repo = await _openRepo('load_existing');
      final container =
          _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());

      final persisted = await _persistGroup(
        container,
        id: 'g-load',
        name: 'Load me',
        timeMinutes: 420,
      );

      final editor = await _loadEditor(container, groupId: 'g-load');
      expect(editor.draft.name, 'Load me');
      expect(editor.draft.id, 'g-load');
      expect(editor.draft.alarms.first.timeMinutes, persisted.alarms.first.timeMinutes);
    });
  });

  // ─── generateSequence ────────────────────────────────────────────────────

  group('generateSequence', () {
    test('produces the requested count of alarms', () async {
      final repo = await _openRepo('gen_count');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.generateSequence(
          startMinutes: 360, intervalMinutes: 7, count: 5);

      expect(_draft(container).alarms, hasLength(5));
    });

    test('alarm times follow start + n * interval', () async {
      final repo = await _openRepo('gen_times');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.generateSequence(
          startMinutes: 360, intervalMinutes: 7, count: 3);

      final times = _draft(container).alarms.map((a) => a.timeMinutes).toList();
      expect(times, [360, 367, 374]);
    });

    test('midnight wrap: start=1430 interval=20 count=3 → 1430 10 30', () async {
      final repo = await _openRepo('gen_wrap');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.generateSequence(
          startMinutes: 1430, intervalMinutes: 20, count: 3);

      final times = _draft(container).alarms.map((a) => a.timeMinutes).toList();
      expect(times, [1430, 10, 30],
          reason: 'times must wrap modulo 1440 to stay in 0–1439');
    });

    test('order is ascending starting from 0', () async {
      final repo = await _openRepo('gen_order');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.generateSequence(
          startMinutes: 360, intervalMinutes: 10, count: 4);

      final orders = _draft(container).alarms.map((a) => a.order).toList();
      expect(orders, [0, 1, 2, 3]);
    });

    test('all osAlarmIds are positive and distinct', () async {
      final repo = await _openRepo('gen_ids');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.generateSequence(
          startMinutes: 360, intervalMinutes: 10, count: 4);

      final ids = _draft(container).alarms.map((a) => a.osAlarmId).toList();
      expect(ids.every((id) => id > 0), isTrue,
          reason: 'all osAlarmIds must be > 0');
      expect(ids.toSet().length, ids.length,
          reason: 'all osAlarmIds must be distinct');
    });

    test('replaces the previous alarm list', () async {
      final repo = await _openRepo('gen_replace');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.generateSequence(
          startMinutes: 360, intervalMinutes: 10, count: 5);
      await editor.generateSequence(
          startMinutes: 420, intervalMinutes: 5, count: 2);

      final alarms = _draft(container).alarms;
      expect(alarms, hasLength(2));
      expect(alarms.first.timeMinutes, 420);
    });
  });

  // ─── addAlarm ────────────────────────────────────────────────────────────

  group('addAlarm', () {
    test('appends an alarm to the list', () async {
      final repo = await _openRepo('add_alarm');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.addAlarm(390);

      expect(_draft(container).alarms, hasLength(1));
      expect(_draft(container).alarms.first.timeMinutes, 390);
    });

    test('new alarm order equals previous count', () async {
      final repo = await _openRepo('add_order');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.generateSequence(
          startMinutes: 360, intervalMinutes: 7, count: 3);
      await editor.addAlarm(400);

      expect(_draft(container).alarms.last.order, 3);
    });

    test('new alarm gets a positive osAlarmId distinct from existing', () async {
      final repo = await _openRepo('add_osid');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.generateSequence(
          startMinutes: 360, intervalMinutes: 7, count: 3);
      final before =
          _draft(container).alarms.map((a) => a.osAlarmId).toSet();

      await editor.addAlarm(400);

      final added = _draft(container).alarms.last;
      expect(added.osAlarmId, greaterThan(0));
      expect(before.contains(added.osAlarmId), isFalse,
          reason: 'new alarm must have a fresh osAlarmId');
    });
  });

  // ─── removeAlarm ─────────────────────────────────────────────────────────

  group('removeAlarm', () {
    test('removes the alarm with the given id', () async {
      final repo = await _openRepo('remove_alarm');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.generateSequence(
          startMinutes: 360, intervalMinutes: 7, count: 3);
      final targetId = _draft(container).alarms[1].id;

      editor.removeAlarm(targetId);

      expect(_draft(container).alarms.any((a) => a.id == targetId), isFalse);
      expect(_draft(container).alarms, hasLength(2));
    });

    test('re-assigns contiguous orders after removal', () async {
      final repo = await _openRepo('remove_order');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.generateSequence(
          startMinutes: 360, intervalMinutes: 7, count: 4);
      final removeId = _draft(container).alarms[1].id;

      editor.removeAlarm(removeId);

      final orders = _draft(container).alarms.map((a) => a.order).toList();
      expect(orders, [0, 1, 2]);
    });

    test('preserves osAlarmIds of remaining alarms', () async {
      final repo = await _openRepo('remove_osid');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.generateSequence(
          startMinutes: 360, intervalMinutes: 7, count: 3);
      final alarmsBefore = Map.fromEntries(
        _draft(container).alarms.map((a) => MapEntry(a.id, a.osAlarmId)),
      );
      final removeId = _draft(container).alarms[0].id;

      editor.removeAlarm(removeId);

      for (final alarm in _draft(container).alarms) {
        expect(alarm.osAlarmId, alarmsBefore[alarm.id],
            reason: 'osAlarmId must not change on removal of sibling');
      }
    });
  });

  // ─── updateAlarmTime ─────────────────────────────────────────────────────

  group('updateAlarmTime', () {
    test('changes timeMinutes for the targeted alarm', () async {
      final repo = await _openRepo('update_time');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.generateSequence(
          startMinutes: 360, intervalMinutes: 7, count: 3);
      final targetId = _draft(container).alarms[1].id;

      editor.updateAlarmTime(targetId, 400);

      final updated = _draft(container).alarms.firstWhere((a) => a.id == targetId);
      expect(updated.timeMinutes, 400);
    });

    test('preserves the osAlarmId of the updated alarm', () async {
      final repo = await _openRepo('update_osid');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.generateSequence(
          startMinutes: 360, intervalMinutes: 7, count: 3);
      final targetId = _draft(container).alarms[1].id;
      final originalOsId = _draft(container).alarms[1].osAlarmId;

      editor.updateAlarmTime(targetId, 400);

      final updated = _draft(container).alarms.firstWhere((a) => a.id == targetId);
      expect(updated.osAlarmId, originalOsId,
          reason: 'editing time must not change the osAlarmId');
    });
  });

  // ─── reorderAlarms ───────────────────────────────────────────────────────

  group('reorderAlarms', () {
    test('moves the alarm from oldIndex to newIndex', () async {
      final repo = await _openRepo('reorder_move');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.generateSequence(
          startMinutes: 360, intervalMinutes: 7, count: 4);
      // times: 360, 367, 374, 381
      final movedId = _draft(container).alarms[0].id; // 360

      editor.reorderAlarms(0, 2); // move first to index 2

      final alarms = _draft(container).alarms;
      expect(alarms[2].id, movedId,
          reason: 'alarm must be at newIndex after reorder');
    });

    test('orders are contiguous 0..n-1 after reorder', () async {
      final repo = await _openRepo('reorder_orders');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.generateSequence(
          startMinutes: 360, intervalMinutes: 7, count: 4);
      editor.reorderAlarms(3, 0);

      final orders = _draft(container).alarms.map((a) => a.order).toList();
      expect(orders, [0, 1, 2, 3]);
    });

    test('preserves osAlarmIds after reorder', () async {
      final repo = await _openRepo('reorder_osid');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.generateSequence(
          startMinutes: 360, intervalMinutes: 7, count: 3);
      final idsBefore = Map.fromEntries(
        _draft(container).alarms.map((a) => MapEntry(a.id, a.osAlarmId)),
      );

      editor.reorderAlarms(0, 2);

      for (final alarm in _draft(container).alarms) {
        expect(alarm.osAlarmId, idsBefore[alarm.id]);
      }
    });
  });

  // ─── setDismissMode ──────────────────────────────────────────────────────

  group('setDismissMode', () {
    test('tap clears wakeProofType', () async {
      final repo = await _openRepo('dismiss_tap_clear');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      // First set wake-proof so there is a type to clear.
      editor.setDismissMode(DismissMode.wakeProof);
      editor.setWakeProofType(WakeProofType.shake);

      editor.setDismissMode(DismissMode.tap);

      final draft = _draft(container);
      expect(draft.dismissMode, DismissMode.tap);
      expect(draft.wakeProofType, isNull,
          reason: 'wakeProofType must be null after switching to tap');
    });

    test('wakeProof defaults wakeProofType to math when it was null', () async {
      final repo = await _openRepo('dismiss_wp_default');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      // New group starts with tap and null wakeProofType.
      expect(_draft(container).wakeProofType, isNull);

      editor.setDismissMode(DismissMode.wakeProof);

      final draft = _draft(container);
      expect(draft.dismissMode, DismissMode.wakeProof);
      expect(draft.wakeProofType, WakeProofType.math,
          reason: 'switching to wakeProof must default type to math');
    });

    test('wakeProof preserves an already-set wakeProofType', () async {
      final repo = await _openRepo('dismiss_wp_preserve');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      editor.setDismissMode(DismissMode.wakeProof);
      editor.setWakeProofType(WakeProofType.qr);

      // Switch to tap and back — type must be re-defaulted to math
      // because tap clearing left it null.
      editor.setDismissMode(DismissMode.tap);
      editor.setDismissMode(DismissMode.wakeProof);

      // After round-trip, defaults to math again.
      expect(_draft(container).wakeProofType, WakeProofType.math);
    });

    test('wakeProof keeps existing non-null wakeProofType on repeated calls',
        () async {
      final repo = await _openRepo('dismiss_wp_keep');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      editor.setDismissMode(DismissMode.wakeProof);
      editor.setWakeProofType(WakeProofType.shake);

      // Calling setDismissMode(wakeProof) again must not override shake.
      editor.setDismissMode(DismissMode.wakeProof);

      expect(_draft(container).wakeProofType, WakeProofType.shake);
    });
  });

  // ─── canSave ─────────────────────────────────────────────────────────────

  group('canSave', () {
    test('true without a name once an alarm exists', () async {
      final repo = await _openRepo('can_save_name');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      await editor.addAlarm(360);

      expect(editor.canSave, isTrue);
    });

    test('false when alarm list is empty', () async {
      final repo = await _openRepo('can_save_alarms');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      editor.setName('Morning');

      expect(editor.canSave, isFalse,
          reason: 'canSave must be false without any alarms');
    });

    test('true when name is non-empty and at least one alarm exists', () async {
      final repo = await _openRepo('can_save_ok');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      editor.setName('Morning');
      await editor.addAlarm(360);

      expect(editor.canSave, isTrue);
    });

    test('a blank name saves as the default name', () async {
      final repo = await _openRepo('can_save_ws');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      editor.setName('   ');
      await editor.addAlarm(360);
      await editor.save();

      expect(repo.getAll().single.name, GroupEditorController.defaultName);
    });
  });

  // ─── save — new group ─────────────────────────────────────────────────────

  group('save() — new group', () {
    test('routes to addGroup: group appears in groupListProvider', () async {
      final repo = await _openRepo('save_new');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      await container.read(groupListProvider.future);

      final editor = await _loadEditor(container);
      editor.setName('Dawn run');
      await editor.addAlarm(360);
      await editor.save();

      final groups = await container.read(groupListProvider.future);
      expect(groups.any((g) => g.name == 'Dawn run'), isTrue,
          reason: 'save() on new group must call addGroup');
    });

    test('createdAt is stamped on save', () async {
      final repo = await _openRepo('save_new_created');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      await container.read(groupListProvider.future);

      final editor = await _loadEditor(container);
      editor.setName('Morning');
      await editor.addAlarm(360);
      await editor.save();

      final groups = await container.read(groupListProvider.future);
      final saved = groups.firstWhere((g) => g.name == 'Morning');
      // createdAt must be a real timestamp (not epoch zero).
      expect(saved.createdAt.millisecondsSinceEpoch, greaterThan(0));
    });
  });

  // ─── save — existing group ────────────────────────────────────────────────

  group('save() — existing group', () {
    test('routes to updateGroup: change is reflected in groupListProvider',
        () async {
      final repo = await _openRepo('save_existing');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());

      await _persistGroup(container, id: 'g-edit', name: 'Old name');

      final editor = await _loadEditor(container, groupId: 'g-edit');
      editor.setName('New name');
      await editor.save();

      final groups = await container.read(groupListProvider.future);
      expect(groups.any((g) => g.id == 'g-edit' && g.name == 'New name'), isTrue,
          reason: 'save() on existing group must call updateGroup');
    });

    test('updatedAt is stamped on save', () async {
      final repo = await _openRepo('save_existing_updated');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());

      final original = await _persistGroup(
        container,
        id: 'g-ts',
        name: 'Timestamp test',
      );

      final editor = await _loadEditor(container, groupId: 'g-ts');
      editor.setName('Updated name');
      await editor.save();

      final groups = await container.read(groupListProvider.future);
      final saved = groups.firstWhere((g) => g.id == 'g-ts');
      expect(
        saved.updatedAt.isAfter(original.updatedAt) ||
            saved.updatedAt == original.updatedAt,
        isTrue,
        reason: 'updatedAt must be >= the original stamp after update',
      );
    });

    test('osAlarmIds of existing alarms are preserved after updateGroup',
        () async {
      final repo = await _openRepo('save_existing_osid');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());

      final persisted = await _persistGroup(
        container,
        id: 'g-osid',
        name: 'Stable ids',
      );
      final originalOsId = persisted.alarms.first.osAlarmId;

      final editor = await _loadEditor(container, groupId: 'g-osid');
      editor.setName('Stable ids renamed');
      await editor.save();

      final groups = await container.read(groupListProvider.future);
      final saved = groups.firstWhere((g) => g.id == 'g-osid');
      expect(saved.alarms.first.osAlarmId, originalOsId,
          reason: 'osAlarmId must be stable across an edit/save cycle');
    });
  });

  // ─── setName / setRepeatDays / other setters ─────────────────────────────

  group('simple setters', () {
    test('setName updates draft name', () async {
      final repo = await _openRepo('set_name');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      editor.setName('Evening');

      expect(_draft(container).name, 'Evening');
    });

    test('setRepeatDays updates repeatDays', () async {
      final repo = await _openRepo('set_repeat');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      editor.setRepeatDays({Weekday.monday, Weekday.friday});

      expect(_draft(container).repeatDays,
          {Weekday.monday, Weekday.friday});
    });

    test('setSnoozeEnabled updates snoozeEnabled', () async {
      final repo = await _openRepo('set_snooze_en');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      editor.setSnoozeEnabled(false);

      expect(_draft(container).snoozeEnabled, isFalse);
    });

    test('setSnoozeDuration updates snoozeDuration', () async {
      final repo = await _openRepo('set_snooze_dur');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      editor.setSnoozeDuration(const Duration(minutes: 10));

      expect(_draft(container).snoozeDuration, const Duration(minutes: 10));
    });

    test('setRingDuration updates ringDuration', () async {
      final repo = await _openRepo('set_ring');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      editor.setRingDuration(const Duration(seconds: 90));

      expect(_draft(container).ringDuration, const Duration(seconds: 90));
    });

    test('setSoundId updates soundId', () async {
      final repo = await _openRepo('set_sound');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      editor.setSoundId('dawn_chorus');

      expect(_draft(container).soundId, 'dawn_chorus');
    });

    test('setVolumeFadeIn updates volumeFadeIn', () async {
      final repo = await _openRepo('set_fade');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      editor.setVolumeFadeIn(const Duration(seconds: 15));

      expect(_draft(container).volumeFadeIn, const Duration(seconds: 15));
    });

    test('setEscalate updates escalate', () async {
      final repo = await _openRepo('set_escalate');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      editor.setEscalate(true);

      expect(_draft(container).escalate, isTrue);
    });

    test('setWakeProofType updates wakeProofType', () async {
      final repo = await _openRepo('set_wp_type');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);

      editor.setDismissMode(DismissMode.wakeProof);
      editor.setWakeProofType(WakeProofType.shake);

      expect(_draft(container).wakeProofType, WakeProofType.shake);
    });
  });

  group('alarm names', () {
    test('setAlarmLabel names one alarm and a blank name clears it', () async {
      final repo = await _openRepo('alarm_label');
      final container = _makeContainer(repo: repo, scheduler: FakeAlarmScheduler());
      final editor = await _loadEditor(container);
      await editor.addAlarm(360);
      await editor.addAlarm(367);
      final first = _draft(container).alarms.first.id;

      editor.setAlarmLabel(first, '  Feet on the floor ');
      expect(_draft(container).alarms.first.label, 'Feet on the floor');
      expect(_draft(container).alarms.last.label, isNull);

      editor.setAlarmLabel(first, '   ');
      expect(_draft(container).alarms.first.label, isNull);
    });
  });
}
