/// Riverpod Notifier backing the Group Editor create/edit flow.
///
/// **State:** [AsyncValue<AlarmGroup>] — the in-progress draft.
///
/// **New group** (no [groupId]): state resolves immediately to a fresh
/// [AlarmGroup] with these defaults:
/// - Name: `''` — the user must provide one before saving.
/// - Alarms: `[]` — intended entry point is [generateSequence].
/// - Repeat days: empty (one-shot next occurrence).
/// - Dismiss mode: `tap`.
/// - All other fields: [AlarmGroup] constructor defaults (snooze on, 5 min;
///   ring 60 s; volume fade-in 8 s; escalate off; sound `'pulse'`).
///
/// **Edit group** ([groupId] provided): state is [AsyncLoading] until the
/// matching group is fetched from [groupListProvider], then [AsyncData].
///
/// All mutations update the draft immutably via [AlarmGroup.copyWith].
/// No OS/platform imports — the controller is pure Dart and fully
/// host-testable.
library;

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/state/alarm_repository_provider.dart';
import 'package:wake/state/group_list_provider.dart';

part 'editor_controller.g.dart';

const _uuid = Uuid();

/// Backing notifier for the Group Editor create/edit flow.
///
/// Instantiate via:
/// ```dart
/// // New group
/// ref.watch(groupEditorControllerProvider());
///
/// // Edit existing group
/// ref.watch(groupEditorControllerProvider(groupId: 'some-id'));
/// ```
@riverpod
class GroupEditorController extends _$GroupEditorController {
  /// Null when creating a new group; the id of the group being edited
  /// otherwise. Set once per [build] call; stable across mutation calls.
  String? _groupId;

  @override
  Future<AlarmGroup> build({String? groupId}) async {
    _groupId = groupId;
    if (groupId == null) {
      return _freshGroup();
    }
    // Load from the authoritative list provider; avoids a direct repo
    // read and stays reactive to external changes to the list.
    final groups = await ref.read(groupListProvider.future);
    return groups.firstWhere(
      (g) => g.id == groupId,
      orElse: () => throw StateError(
        'Group "$groupId" not found in groupListProvider.',
      ),
    );
  }

  // ─── Draft access ──────────────────────────────────────────────────────────

  /// The current editor draft.
  ///
  /// Callers must await the provider's [.future] before reading this or
  /// invoking any mutation, otherwise [StateError] is thrown.
  AlarmGroup get draft => state.requireValue;

  /// Name given to a sequence saved without one.
  static const defaultName = 'Wake sequence';

  /// Whether the draft can be saved: it needs at least one alarm. A blank
  /// name is fine — [save] falls back to [defaultName].
  bool get canSave {
    if (!state.hasValue) return false;
    return state.requireValue.alarms.isNotEmpty;
  }

  // ─── Sequence generator ────────────────────────────────────────────────────

  /// Generates [count] alarms starting at [startMinutes] with [intervalMinutes]
  /// spacing, **replacing** the current alarm list.
  ///
  /// Times are taken `% 1440` so they always stay in the valid 0–1439 range.
  /// Example: start = 1430, interval = 20, count = 3 → times 1430, 10, 30
  /// (wrapping through midnight).
  ///
  /// Each alarm receives a new [Alarm.osAlarmId] from the repository's
  /// persisted counter and an [Alarm.order] equal to its 0-based position.
  Future<void> generateSequence({
    required int startMinutes,
    required int intervalMinutes,
    required int count,
  }) async {
    final repo = await ref.read(alarmRepositoryProvider.future);
    final d = draft;

    final alarms = <Alarm>[];
    for (var i = 0; i < count; i++) {
      final timeMinutes = (startMinutes + i * intervalMinutes) % 1440;
      alarms.add(Alarm(
        id: _uuid.v4(),
        osAlarmId: repo.allocateOsAlarmId(),
        timeMinutes: timeMinutes,
        order: i,
      ));
    }
    state = AsyncData(d.copyWith(alarms: alarms));
  }

  // ─── Alarm list mutations ──────────────────────────────────────────────────

  /// Appends a new alarm at [timeMinutes] to the end of the list.
  ///
  /// Allocates a fresh [Alarm.osAlarmId] from the repository counter.
  /// The new alarm's [Alarm.order] equals the current list length.
  Future<void> addAlarm(int timeMinutes) async {
    final repo = await ref.read(alarmRepositoryProvider.future);
    final d = draft;

    final newAlarm = Alarm(
      id: _uuid.v4(),
      osAlarmId: repo.allocateOsAlarmId(),
      timeMinutes: timeMinutes,
      order: d.alarms.length,
    );
    state = AsyncData(d.copyWith(alarms: [...d.alarms, newAlarm]));
  }

  /// Removes the alarm with [alarmId] and re-assigns contiguous [Alarm.order]
  /// values (0, 1, 2, …) to the remaining alarms.
  ///
  /// The [Alarm.osAlarmId] of every surviving alarm is preserved.
  void removeAlarm(String alarmId) {
    final d = draft;
    final remaining = d.alarms.where((a) => a.id != alarmId).toList();
    final reordered = remaining
        .asMap()
        .entries
        .map((e) => e.value.copyWith(order: e.key))
        .toList();
    state = AsyncData(d.copyWith(alarms: reordered));
  }

  /// Updates [timeMinutes] on the alarm identified by [alarmId].
  ///
  /// The [Alarm.osAlarmId] is unchanged — OS cancels depend on id stability.
  void updateAlarmTime(String alarmId, int timeMinutes) {
    final d = draft;
    final alarms = d.alarms.map((a) {
      if (a.id != alarmId) return a;
      return a.copyWith(timeMinutes: timeMinutes);
    }).toList();
    state = AsyncData(d.copyWith(alarms: alarms));
  }

  /// Names the alarm identified by [alarmId]. A blank [label] removes the
  /// name.
  void setAlarmLabel(String alarmId, String label) {
    final trimmed = label.trim();
    final d = draft;
    final alarms = d.alarms.map((a) {
      if (a.id != alarmId) return a;
      return trimmed.isEmpty
          ? a.copyWith(clearLabel: true)
          : a.copyWith(label: trimmed);
    }).toList();
    state = AsyncData(d.copyWith(alarms: alarms));
  }

  /// Moves the alarm at [oldIndex] to [newIndex], then re-assigns contiguous
  /// [Alarm.order] values.
  ///
  /// Callers using Flutter's [ReorderableListView] should pass the `newIndex`
  /// value that widget provides (already adjusted for the removal).
  void reorderAlarms(int oldIndex, int newIndex) {
    final d = draft;
    final alarms = [...d.alarms];
    final item = alarms.removeAt(oldIndex);
    alarms.insert(newIndex, item);
    final reordered = alarms
        .asMap()
        .entries
        .map((e) => e.value.copyWith(order: e.key))
        .toList();
    state = AsyncData(d.copyWith(alarms: reordered));
  }

  // ─── Group-level setters ───────────────────────────────────────────────────

  void setName(String name) =>
      state = AsyncData(draft.copyWith(name: name));

  void setRepeatDays(Set<Weekday> days) =>
      state = AsyncData(draft.copyWith(repeatDays: days));

  /// Sets the dismiss mode.
  ///
  /// - [DismissMode.tap]: clears [AlarmGroup.wakeProofType] via the
  ///   `clearWakeProofType` flag on [AlarmGroup.copyWith].
  /// - [DismissMode.wakeProof]: sets [AlarmGroup.wakeProofType] to
  ///   [WakeProofType.math] when it is currently null; preserves an
  ///   already-set type.
  void setDismissMode(DismissMode mode) {
    final d = draft;
    if (mode == DismissMode.tap) {
      state = AsyncData(d.copyWith(
        dismissMode: DismissMode.tap,
        clearWakeProofType: true,
      ));
    } else {
      state = AsyncData(d.copyWith(
        dismissMode: DismissMode.wakeProof,
        wakeProofType: d.wakeProofType ?? WakeProofType.math,
      ));
    }
  }

  void setWakeProofType(WakeProofType type) =>
      state = AsyncData(draft.copyWith(wakeProofType: type));

  void setSnoozeEnabled(bool enabled) =>
      state = AsyncData(draft.copyWith(snoozeEnabled: enabled));

  void setSnoozeDuration(Duration duration) =>
      state = AsyncData(draft.copyWith(snoozeDuration: duration));

  void setRingDuration(Duration duration) =>
      state = AsyncData(draft.copyWith(ringDuration: duration));

  void setSoundId(String soundId) =>
      state = AsyncData(draft.copyWith(soundId: soundId));

  void setVolumeFadeIn(Duration duration) =>
      state = AsyncData(draft.copyWith(volumeFadeIn: duration));

  void setEscalate(bool escalate) =>
      state = AsyncData(draft.copyWith(escalate: escalate));

  // ─── Persistence ──────────────────────────────────────────────────────────

  /// Persists the current draft.
  ///
  /// - **New group** (_groupId is null): calls [GroupList.addGroup], which
  ///   allocates fresh [Alarm.osAlarmId]s for every alarm before writing.
  /// - **Existing group**: calls [GroupList.updateGroup], which preserves
  ///   every alarm's [Alarm.osAlarmId] and stamps [AlarmGroup.updatedAt].
  Future<void> save() async {
    final name = draft.name.trim();
    final d = draft.copyWith(name: name.isEmpty ? defaultName : name);
    final notifier = ref.read(groupListProvider.notifier);
    if (_groupId == null) {
      await notifier.addGroup(d);
    } else {
      await notifier.updateGroup(d.copyWith(updatedAt: DateTime.now().toUtc()));
    }
  }

  // ─── Private helpers ──────────────────────────────────────────────────────

  AlarmGroup _freshGroup() {
    final now = DateTime.now().toUtc();
    return AlarmGroup(
      id: _uuid.v4(),
      name: '',
      alarms: const [],
      createdAt: now,
      updatedAt: now,
    );
  }
}
