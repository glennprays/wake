/// Riverpod AsyncNotifier for the list of [AlarmGroup] records.
///
/// Loads from [alarmRepositoryProvider] on first access and after any mutation.
/// Mutation methods keep persistence and the OS schedule in sync, then
/// invalidate the list so it is rebuilt from the authoritative persisted state.
///
/// **Serialization:** every mutator runs its whole body on one per-container
/// queue. Without it a reconcile landing between `scheduler.arm` and
/// `repo.upsert` would see the group as disabled and cancel the alarms just
/// armed. Bodies read through the [ProviderContainer] captured when the
/// mutator was called, never through `ref`: Riverpod recreates the notifier on
/// every rebuild, so a queued body may outlive the notifier that queued it.
library;

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/scheduling_planner.dart';
import 'package:wake/services/sound_catalog.dart';
import 'package:wake/state/alarm_repository_provider.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/state/clock_provider.dart';
import 'package:wake/state/sound_library_provider.dart';

part 'group_list_provider.g.dart';

/// Exposes all [AlarmGroup] records and provides mutations that keep
/// persistence and the OS scheduler in sync.
///
/// Kept alive ([keepAlive: true]) because the group list is the core data of
/// the app and must persist for its entire lifetime — auto-disposing it between
/// async mutation gaps would invalidate the notifier's [Ref] mid-operation.
/// One mutation queue per container, shared by every [GroupList] instance.
final _queues = Expando<_Queue>('groupListQueue');

class _Queue {
  Future<void> _tail = Future.value();

  Future<T> run<T>(Future<T> Function() task) {
    final result = _tail.then((_) => task());
    _tail = result.then((_) {}, onError: (Object _) {});
    return result;
  }
}

const _uuid = Uuid();

/// Exposes all [AlarmGroup] records and provides mutations that keep
/// persistence and the OS scheduler in sync.
///
/// Kept alive ([keepAlive: true]) because the group list is the core data of
/// the app and must persist for its entire lifetime.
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
  Future<void> addGroup(AlarmGroup group) => _enqueue((c) async {
        final repo = await c.read(alarmRepositoryProvider.future);
        final alarmsWithIds = [
          for (final alarm in group.alarms)
            alarm.copyWith(osAlarmId: repo.allocateOsAlarmId()),
        ];
        await repo.upsert(group.copyWith(alarms: alarmsWithIds));
        c.invalidate(groupListProvider);
      });

  /// Persists an updated [group] and brings its OS alarms in line.
  ///
  /// An armed group is re-armed first: if that throws, nothing is persisted.
  /// The reconcile afterwards cancels alarms removed from the chain. Existing
  /// [Alarm.osAlarmId]s are left unchanged (stable across edits).
  Future<void> updateGroup(AlarmGroup group) => _enqueue((c) async {
        final repo = await c.read(alarmRepositoryProvider.future);
        if (group.enabled) {
          final scheduler = await c.read(alarmSchedulerProvider.future);
          await scheduler.arm((await _playable(c, [group])).single);
        }
        await repo.upsert(group);
        await _reconcileOnce(c);
      });

  /// Cancels the group's OS alarms and removes it from persistence.
  Future<void> deleteGroup(String id) => _enqueue((c) async {
        final repo = await c.read(alarmRepositoryProvider.future);
        final group = repo.getById(id);
        if (group != null) {
          final scheduler = await c.read(alarmSchedulerProvider.future);
          await scheduler.disarm(group);
        }
        await repo.delete(id);
        c.invalidate(groupListProvider);
      });

  /// Arms or disarms [group]. Either way a pending skip is cleared.
  ///
  /// **Arm order:** the scheduler runs first. If it throws (e.g.,
  /// [ExactAlarmPermissionException] on Android 12+), the repository is not
  /// updated, leaving the persisted state unchanged so the caller can surface
  /// the error and let the user retry.
  Future<void> setArmed(AlarmGroup group, bool armed) => _enqueue((c) async {
        final repo = await c.read(alarmRepositoryProvider.future);
        final scheduler = await c.read(alarmSchedulerProvider.future);
        final updated = group.copyWith(enabled: armed, clearSkipDate: true);
        if (armed) {
          final playable = (await _playable(c, [updated])).single;
          await scheduler.arm(playable);
          await repo.upsert(playable);
        } else {
          await scheduler.disarm(updated);
          await repo.upsert(updated);
        }
        c.invalidate(groupListProvider);
      });

  /// Brings the OS schedule in line with persistence: clears past skips,
  /// schedules next occurrences (recurrence rollover) and disarms one-shot
  /// groups whose alarms have all fired.
  Future<void> reconcile() => _enqueue(_reconcileOnce);

  /// "I'm up": cancels what is left of [group]'s current chain. A repeating
  /// group skips the rest of today; a one-shot group is disarmed.
  ///
  /// Known limit: the skip is one calendar date, so a chain that crosses
  /// midnight still rings its after-midnight nags.
  Future<void> stopRemaining(AlarmGroup group) => _enqueue((c) async {
        final scheduler = await c.read(alarmSchedulerProvider.future);
        await scheduler.stopAllRemaining(group);
        final repo = await c.read(alarmRepositoryProvider.future);
        final stored = repo.getById(group.id);
        if (stored == null) return;
        await repo.upsert(
          stored.repeatDays.isEmpty
              ? stored.copyWith(enabled: false)
              : stored.copyWith(skipDate: _today(c)),
        );
        await _reconcileOnce(c);
      });

  /// Skips the next occurrence of an armed repeating group.
  Future<void> skipNext(String groupId) => _enqueue((c) async {
        final repo = await c.read(alarmRepositoryProvider.future);
        final group = repo.getById(groupId);
        if (group == null || !group.enabled || group.repeatDays.isEmpty) {
          return;
        }
        final location = c.read(timezoneLocationProvider)();
        final now = tz.TZDateTime.from(c.read(clockProvider)(), location);
        final plan = planGroup(group, location: location, now: now);
        if (plan.isEmpty) return;
        final first = plan
            .map((s) => s.fireAtUtc)
            .reduce((a, b) => a.isBefore(b) ? a : b);
        final local = tz.TZDateTime.from(first, location);
        await repo.upsert(
          group.copyWith(
            skipDate: DateTime.utc(local.year, local.month, local.day),
          ),
        );
        await _reconcileOnce(c);
      });

  /// Undoes [skipNext].
  Future<void> clearSkip(String groupId) => _enqueue((c) async {
        final repo = await c.read(alarmRepositoryProvider.future);
        final group = repo.getById(groupId);
        if (group == null) return;
        await repo.upsert(group.copyWith(clearSkipDate: true));
        await _reconcileOnce(c);
      });

  /// Adds every group in [groups] as a new, disarmed group with fresh ids.
  /// Never overwrites. Returns how many were added.
  Future<int> importGroups(List<AlarmGroup> groups) => _enqueue((c) async {
        final repo = await c.read(alarmRepositoryProvider.future);
        for (final group in groups) {
          await repo.upsert(
            group.copyWith(
              id: _uuid.v4(),
              enabled: false,
              clearSkipDate: true,
              alarms: [
                for (final alarm in group.alarms)
                  alarm.copyWith(
                    id: _uuid.v4(),
                    osAlarmId: repo.allocateOsAlarmId(),
                  ),
              ],
            ),
          );
        }
        c.invalidate(groupListProvider);
        return groups.length;
      });

  /// "Test this group now": rings its first alarm in a moment. Changes no
  /// schedule.
  Future<void> testGroup(AlarmGroup group) => _enqueue((c) async {
        final scheduler = await c.read(alarmSchedulerProvider.future);
        await scheduler.test((await _playable(c, [group])).single);
      });

  // ─── Private ──────────────────────────────────────────────────────────────

  Future<T> _enqueue<T>(Future<T> Function(ProviderContainer c) task) {
    // Captured synchronously while this notifier's ref is current.
    final c = ref.container;
    final queue = _queues[c] ??= _Queue();
    return queue.run(() => task(c));
  }

  /// Body of [reconcile]; call directly from inside a queued body (awaiting
  /// the public [reconcile] there would deadlock the queue).
  static Future<void> _reconcileOnce(ProviderContainer c) async {
    final repo = await c.read(alarmRepositoryProvider.future);
    final scheduler = await c.read(alarmSchedulerProvider.future);
    final today = _today(c);
    for (final group in repo.getAll()) {
      final skip = group.skipDate;
      if (skip != null && skip.isBefore(today)) {
        await repo.upsert(group.copyWith(clearSkipDate: true));
      }
    }
    final consumed =
        await scheduler.reconcile(await _playable(c, repo.getAll()));
    for (final id in consumed) {
      final group = repo.getById(id);
      if (group == null) continue;
      await repo.upsert(group.copyWith(enabled: false, clearSkipDate: true));
    }
    c.invalidate(groupListProvider);
  }

  /// Today's local calendar date, as the model stores dates (UTC midnight).
  static DateTime _today(ProviderContainer c) {
    final location = c.read(timezoneLocationProvider)();
    final now = tz.TZDateTime.from(c.read(clockProvider)(), location);
    return DateTime.utc(now.year, now.month, now.day);
  }

  /// [groups] with any missing imported sound swapped for the device default
  /// (persisted): the plugin would otherwise ring silent.
  static Future<List<AlarmGroup>> _playable(
    ProviderContainer c,
    List<AlarmGroup> groups,
  ) async {
    final out = <AlarmGroup>[];
    for (final group in groups) {
      if (isImportedSound(group.soundId)) {
        final library = await c.read(soundLibraryProvider.future);
        if (!await library.exists(group.soundId)) {
          final fixed = group.copyWith(soundId: systemDefaultSoundId);
          final repo = await c.read(alarmRepositoryProvider.future);
          if (repo.getById(group.id) != null) await repo.upsert(fixed);
          out.add(fixed);
          continue;
        }
      }
      out.add(group);
    }
    return out;
  }
}
