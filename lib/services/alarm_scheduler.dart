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

/// One OS alarm that is currently ringing, traced back to its chain step.
class RingingAlarm {
  const RingingAlarm({
    required this.osAlarmId,
    required this.groupId,
    required this.alarmId,
    required this.firedAt,
    required this.isSnooze,
    required this.isTest,
  });

  /// The OS request code that is sounding: a chain id, a snooze id or the
  /// test id.
  final int osAlarmId;
  final String groupId;
  final String alarmId;

  /// The instant the alarm was scheduled to fire.
  final DateTime firedAt;

  /// Whether this is a snooze re-fire rather than the chain alarm itself.
  final bool isSnooze;

  /// Whether this is a "test this group now" ring.
  final bool isTest;

  @override
  bool operator ==(Object other) =>
      other is RingingAlarm &&
      other.osAlarmId == osAlarmId &&
      other.groupId == groupId &&
      other.alarmId == alarmId &&
      other.firedAt == firedAt &&
      other.isSnooze == isSnooze &&
      other.isTest == isTest;

  @override
  int get hashCode =>
      Object.hash(osAlarmId, groupId, alarmId, firedAt, isSnooze, isTest);

  @override
  String toString() =>
      'RingingAlarm($osAlarmId, $groupId/$alarmId, '
      'firedAt: $firedAt, snooze: $isSnooze, test: $isTest)';
}

/// The OS refused to schedule an alarm even though the exact-alarm capability
/// is on.
class ArmFailedException implements Exception {
  const ArmFailedException();

  String get message =>
      "Can't schedule this sequence. Android refused the alarm. Arm it again.";

  @override
  String toString() => message;
}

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

  /// Brings the OS schedule in line with [groups] — the full persisted set.
  ///
  /// Schedules the next occurrence of every enabled alarm of every enabled
  /// group, leaves alarms that are ringing or already correctly scheduled
  /// alone, and cancels OS alarms that no longer belong to an enabled alarm.
  /// Called after every ring start/end (recurrence rollover), on cold start,
  /// boot, app update, time/zone change and permission regrant. Idempotent;
  /// never throws on a revoked capability (does nothing instead).
  ///
  /// Returns the ids of enabled one-shot groups whose alarms have all fired
  /// (nothing left scheduled): the caller disarms them.
  Future<Set<String>> reconcile(List<AlarmGroup> groups);

  /// The currently-ringing OS alarms: emits the current set on listen, then on
  /// every change.
  Stream<List<RingingAlarm>> watchRinging();

  /// "Test this group now": rings the group's first alarm in a moment, with
  /// the group's ring settings, without touching its schedule.
  Future<void> test(AlarmGroup group);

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
