/// Turns an [AlarmGroup] into the concrete set of OS alarms to schedule.
///
/// Pure and deterministic: the same `(group, location, now)` always yields the
/// same plan, so re-arming an already-armed group never double-schedules — the
/// scheduler (Phase 2b) keys cancel/set off each [ScheduledAlarm.osAlarmId].
/// Each entry's [ScheduledAlarm.fireAtUtc] is UTC so the OS layer just hands it
/// to `AlarmManager`.
library;

import 'package:timezone/timezone.dart' as tz;
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/recurrence.dart';

/// One OS alarm to schedule: a stable [osAlarmId] paired with its next fire
/// instant in UTC, tagged with the owning group/alarm.
///
/// This is the boundary value the planner emits and the scheduler consumes — it
/// carries no timezone object, only a UTC [DateTime], so nothing downstream
/// needs the `timezone` package.
class ScheduledAlarm {
  ScheduledAlarm({
    required this.osAlarmId,
    required this.fireAtUtc,
    required this.groupId,
    required this.alarmId,
  }) : assert(fireAtUtc.isUtc, 'fireAtUtc must be UTC');

  /// Stable OS request code (one exact alarm per chain step).
  final int osAlarmId;

  /// Absolute fire instant in UTC.
  final DateTime fireAtUtc;

  /// Owning [AlarmGroup.id].
  final String groupId;

  /// Owning [Alarm.id].
  final String alarmId;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ScheduledAlarm &&
        osAlarmId == other.osAlarmId &&
        fireAtUtc == other.fireAtUtc &&
        groupId == other.groupId &&
        alarmId == other.alarmId;
  }

  @override
  int get hashCode => Object.hash(osAlarmId, fireAtUtc, groupId, alarmId);

  @override
  String toString() =>
      'ScheduledAlarm(osAlarmId: $osAlarmId, fireAtUtc: ${fireAtUtc.toIso8601String()}, '
      'groupId: $groupId, alarmId: $alarmId)';
}

/// Plans the OS alarms for [group] at [now] in [location].
///
/// For every **enabled** alarm in an **enabled** group, computes its next fire
/// via [nextFireFor] and pairs it with the alarm's stable [Alarm.osAlarmId].
/// A disabled or empty group yields an empty plan; disabled alarms are skipped.
///
/// Throws [ArgumentError] if two enabled alarms share an [Alarm.osAlarmId] —
/// that collision would make OS cancels ambiguous, so it is surfaced early
/// rather than silently double-keyed.
///
/// Entries preserve the group's alarm (chain) order; for a freshly armed
/// staggered group this is also ascending by fire time.
List<ScheduledAlarm> planGroup(
  AlarmGroup group, {
  required tz.Location location,
  required tz.TZDateTime now,
}) {
  if (!group.enabled) return const <ScheduledAlarm>[];

  final plan = <ScheduledAlarm>[];
  final seenIds = <int>{};

  for (final alarm in group.alarms) {
    if (!alarm.enabled) continue;

    if (!seenIds.add(alarm.osAlarmId)) {
      throw ArgumentError.value(
        alarm.osAlarmId,
        'osAlarmId',
        'duplicate osAlarmId among enabled alarms in group "${group.id}"',
      );
    }

    final fire = nextFireFor(alarm, group, location: location, now: now);
    plan.add(ScheduledAlarm(
      osAlarmId: alarm.osAlarmId,
      fireAtUtc: fire.toUtc(),
      groupId: group.id,
      alarmId: alarm.id,
    ));
  }

  return plan;
}
