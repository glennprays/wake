/// Riverpod AsyncNotifier for the list of [AlarmGroup] records.
///
/// Loads from [alarmRepositoryProvider] on first access and after any mutation.
/// Mutation methods persist to the repository and call [Notifier.ref.invalidateSelf]
/// so the list is always rebuilt from the authoritative persisted state.
library;

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/state/alarm_repository_provider.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';

part 'group_list_provider.g.dart';

/// Exposes all [AlarmGroup] records and provides mutations that keep
/// persistence and the OS scheduler in sync.
///
/// Kept alive ([keepAlive: true]) because the group list is the core data of
/// the app and must persist for its entire lifetime — auto-disposing it between
/// async mutation gaps would invalidate the notifier's [Ref] mid-operation.
@Riverpod(keepAlive: true)
class GroupList extends _$GroupList {
  @override
  Future<List<AlarmGroup>> build() async {
    final repo = await ref.watch(alarmRepositoryProvider.future);
    return repo.getAll();
  }

  /// Persists [group] as a new entry.
  ///
  /// Allocates a fresh, stable [Alarm.osAlarmId] from the repository's
  /// persisted counter for every alarm in [group], overwriting any placeholder
  /// the caller passed. This guarantees no two scheduled alarms share an id.
  Future<void> addGroup(AlarmGroup group) async {
    final repo = await ref.read(alarmRepositoryProvider.future);
    final alarmsWithIds = group.alarms.map((alarm) {
      return alarm.copyWith(osAlarmId: repo.allocateOsAlarmId());
    }).toList();
    final finalGroup = group.copyWith(alarms: alarmsWithIds);
    await repo.upsert(finalGroup);
    ref.invalidateSelf();
  }

  /// Persists an updated [group].
  ///
  /// Existing [Alarm.osAlarmId]s are left unchanged (stable across edits per
  /// build-spec §4). If the caller added new alarms they must pre-allocate ids
  /// via [AlarmRepository.allocateOsAlarmId] before calling this.
  Future<void> updateGroup(AlarmGroup group) async {
    final repo = await ref.read(alarmRepositoryProvider.future);
    await repo.upsert(group);
    ref.invalidateSelf();
  }

  /// Removes the group identified by [id] from persistence.
  Future<void> deleteGroup(String id) async {
    final repo = await ref.read(alarmRepositoryProvider.future);
    await repo.delete(id);
    ref.invalidateSelf();
  }

  /// Arms or disarms [group]: first delegates to the scheduler (so OS alarms
  /// are scheduled / cancelled), then persists the new [enabled] state.
  ///
  /// **Arm order:** the scheduler runs first. If it throws (e.g.,
  /// [ExactAlarmPermissionException] on Android 12+), the repository is not
  /// updated, leaving the persisted state unchanged so the caller can surface
  /// the error and let the user retry.
  ///
  /// **Disarm order:** cancels OS alarms, then persists.
  Future<void> setArmed(AlarmGroup group, bool armed) async {
    final repo = await ref.read(alarmRepositoryProvider.future);
    final scheduler = await ref.read(alarmSchedulerProvider.future);
    final updated = group.copyWith(enabled: armed);
    if (armed) {
      await scheduler.arm(updated);
      await repo.upsert(updated);
    } else {
      await scheduler.disarm(updated);
      await repo.upsert(updated);
    }
    ref.invalidateSelf();
  }
}
