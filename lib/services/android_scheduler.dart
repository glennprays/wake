/// Android implementation of [AlarmScheduler], backed by the `alarm` package
/// (gdelataillade, ADR 0002) — the **only** file that imports the OS alarm
/// layer (the scheduler seam, ADR 0001).
///
/// Reliability shape (build-spec §6, ADR 0003): one exact alarm per chain step
/// keyed by [Alarm.osAlarmId], each scheduled with `setAlarmClock()` semantics
/// + a full-screen-intent + foreground-service ring via the plugin. Arming is
/// blocked when the exact-alarm capability is off; boot re-arm degrades
/// gracefully when it has been revoked.
///
/// The translation logic worth testing lives in pure helpers
/// ([toAlarmSettings], [snoozeIdFor], `planGroup`) and is exercised on host. The
/// `Alarm.set`/`Alarm.stop` calls are method-channel and only run on a device,
/// so they sit behind the thin [AlarmApi] seam (faked in orchestration tests,
/// real plugin in production).
library;

// Prefixed: the `alarm` package's `Alarm`/`AlarmSettings` would clash with the
// model's `Alarm`. Everything OS-facing goes through `ap.`.
import 'package:alarm/alarm.dart' as ap;
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/data/alarm_repository.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/alarm_scheduler.dart';
import 'package:wake/services/alarm_settings_mapper.dart';
import 'package:wake/services/exact_alarm_permission.dart';
import 'package:wake/services/scheduling_planner.dart';

/// Initializes the `alarm` plugin backend: opens its storage and reschedules
/// any alarms it persisted before the process died (its own re-arm pass).
///
/// Exposed here so the sole `package:alarm` dependency stays inside the
/// scheduler layer — the app bootstrap calls this instead of importing the OS
/// alarm API directly (ADR 0001 seam). Call once during startup, after the
/// timezone database is initialized.
Future<void> initAlarmBackend() => ap.Alarm.init();

/// Thin seam over the `alarm` plugin's static calls.
///
/// Lets the scheduler's orchestration (permission gating, idempotent
/// cancel-then-set, snooze-id reuse) be host-tested with a fake. Production uses
/// [PluginAlarmApi]; its calls go over a method channel and only run on device.
abstract interface class AlarmApi {
  /// Schedules (or replaces, same id) an exact alarm. Returns success.
  Future<bool> set(ap.AlarmSettings settings);

  /// Cancels the alarm with [id]. No-op if none is scheduled.
  Future<bool> stop(int id);
}

/// Real [AlarmApi] forwarding to the `alarm` plugin's static surface.
class PluginAlarmApi implements AlarmApi {
  const PluginAlarmApi();

  @override
  Future<bool> set(ap.AlarmSettings settings) =>
      ap.Alarm.set(alarmSettings: settings);

  @override
  Future<bool> stop(int id) => ap.Alarm.stop(id);
}

/// Schedules an [AlarmGroup]'s alarms as independent exact OS alarms.
class AndroidAlarmScheduler implements AlarmScheduler {
  AndroidAlarmScheduler({
    required AlarmRepository repository,
    required tz.Location Function() resolveLocation,
    required ExactAlarmGate exactAlarmGate,
    AlarmApi alarmApi = const PluginAlarmApi(),
    DateTime Function() clock = DateTime.now,
  })  : _repo = repository,
        _locationOf = resolveLocation,
        _gate = exactAlarmGate,
        _api = alarmApi,
        _now = clock;

  final AlarmRepository _repo;
  final tz.Location Function() _locationOf;
  final ExactAlarmGate _gate;
  final AlarmApi _api;
  final DateTime Function() _now;

  @override
  Future<void> arm(AlarmGroup group) async {
    final plan = _plan(group);
    // Disabled or has no enabled alarms → nothing to schedule, no gate needed.
    if (plan.isEmpty) return;

    // Block arming with a fix-pointing error when the capability is off
    // (build-spec §6) — surfaced to the user before any OS alarm is queued.
    await requireExactAlarmPermission(_gate);

    for (final scheduled in plan) {
      await _api.set(toAlarmSettings(scheduled, group));
    }
  }

  @override
  Future<void> disarm(AlarmGroup group) => _cancelGroupAlarms(group);

  @override
  Future<void> rearmAll(List<AlarmGroup> groups) async {
    // Degrade gracefully on a revoked capability (build-spec §6): we cannot
    // schedule, so do nothing rather than throw on the boot path. The
    // permission-state-changed broadcast re-triggers a re-arm once re-granted.
    if (!await _gate.canScheduleExactAlarms()) return;

    for (final group in groups) {
      if (!group.enabled) continue;
      // cancel-then-set keyed by osAlarmId → an already-armed group is never
      // double-scheduled, and a tz/time shift cleanly replaces the prior fire.
      for (final scheduled in _plan(group)) {
        await _api.stop(scheduled.osAlarmId);
        await _api.set(toAlarmSettings(scheduled, group));
      }
    }
  }

  @override
  Future<void> stop(int osAlarmId) => _api.stop(osAlarmId);

  @override
  Future<void> snooze({
    required Alarm alarm,
    required AlarmGroup group,
    required Duration duration,
  }) async {
    final snoozeId = snoozeIdFor(alarm.osAlarmId);
    // Cancel any prior snooze for this alarm first so it never double-rings.
    await _api.stop(snoozeId);
    final fireAt = _now().add(duration);
    await _api.set(toSnoozeAlarmSettings(alarm, group, fireAt: fireAt));
  }

  @override
  Future<void> stopAllRemaining(AlarmGroup group) => _cancelGroupAlarms(group);

  /// Re-arms every persisted group — the entrypoint a boot / package-replaced /
  /// timezone-change bridge calls. Reads from the injected [AlarmRepository] so
  /// the native side only has to invoke one method.
  ///
  /// Idempotent and keyed by [Alarm.osAlarmId] via [rearmAll].
  Future<void> rearmAllFromRepository() => rearmAll(_repo.getAll());

  /// Cancels a group's currently-pending OS alarms — both the chain steps and
  /// any in-flight snooze. Shared by [disarm] (caller also persists
  /// `enabled = false`) and [stopAllRemaining] ("I'm up": leaves the group
  /// enabled so future recurrence re-arms on the next rollover / boot — this
  /// does NOT reschedule the next occurrence here).
  Future<void> _cancelGroupAlarms(AlarmGroup group) async {
    for (final alarm in group.alarms) {
      await _api.stop(alarm.osAlarmId);
      await _api.stop(snoozeIdFor(alarm.osAlarmId));
    }
  }

  /// Pure plan for [group] at the current instant in the resolved device zone.
  List<ScheduledAlarm> _plan(AlarmGroup group) {
    final location = _locationOf();
    final now = tz.TZDateTime.from(_now(), location);
    return planGroup(group, location: location, now: now);
  }
}
