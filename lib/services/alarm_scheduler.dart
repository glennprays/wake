/// The abstract seam that quarantines the OS alarm layer (ADR 0001).
///
/// Every platform difference lives behind this interface. The Android
/// implementation (`android_scheduler.dart`, Phase 2b) is the only place that
/// imports OS/platform alarm APIs; app logic, state, and UI depend on this
/// interface and never on an impl. Adding iOS later = write `ios_scheduler.dart`
/// against AlarmKit; nothing else changes.
///
/// This file is pure Dart — no Flutter, no platform channels, no `alarm`
/// package. It only knows the locked data model.
library;

import 'package:wake/models/alarm_models.dart';

/// Schedules and cancels the OS-level alarms backing an [AlarmGroup].
///
/// Implementations translate a group's enabled alarms into one exact OS alarm
/// per chain step (keyed by [Alarm.osAlarmId]) using `setAlarmClock()`
/// semantics. All methods are idempotent with respect to a group's
/// [Alarm.osAlarmId]s so re-arming an already-armed group never
/// double-schedules (build-spec §4 — duplicate prevention).
abstract interface class AlarmScheduler {
  /// Schedules every enabled alarm in an enabled [group] for its next valid
  /// occurrence (per `repeatDays`/`skipDate`). A no-op for a disabled group.
  ///
  /// Idempotent: re-arming an already-armed group re-keys off each
  /// [Alarm.osAlarmId] rather than allocating new OS alarms.
  Future<void> arm(AlarmGroup group);

  /// Cancels all of the [group]'s scheduled OS alarms.
  Future<void> disarm(AlarmGroup group);

  /// Re-arms all enabled [groups] from persistence after the OS clears pending
  /// alarms — `BOOT_COMPLETED`, `MY_PACKAGE_REPLACED`, `TIMEZONE_CHANGED`,
  /// `TIME_SET`, `DATE_CHANGED`. Idempotent and keyed by [Alarm.osAlarmId];
  /// must never double-schedule an already-armed group.
  Future<void> rearmAll(List<AlarmGroup> groups);

  /// Silences a single currently-ringing OS alarm by its [osAlarmId].
  ///
  /// This stops the foreground-service audio/vibration for that one alarm
  /// (the `alarm` plugin keeps playing until the alarm is explicitly stopped).
  /// It is distinct from [disarm]: it touches exactly one OS alarm and leaves
  /// the rest of the chain — and the group's future recurrence — untouched.
  /// Idempotent: a no-op if nothing with [osAlarmId] is currently ringing.
  Future<void> stop(int osAlarmId);

  /// Schedules a one-shot re-fire of [alarm] at `now + duration`, independent
  /// of the chain (build-spec §4). Cancels any prior snooze PendingIntent for
  /// this alarm so it never double-rings. [group] supplies the ring/dismiss
  /// context the firing UI needs.
  Future<void> snooze({
    required Alarm alarm,
    required AlarmGroup group,
    required Duration duration,
  });

  /// "I'm up" — cancels every alarm in [group] still pending for the current
  /// occurrence, without disarming the group's future recurrence.
  Future<void> stopAllRemaining(AlarmGroup group);
}
