/// Providers for the "next alarm" indicator.
///
/// [nextAlarmProvider] computes the soonest upcoming alarm across all enabled
/// groups by delegating to [planGroup] (the same pure function the scheduler
/// uses). The clock and timezone location are injected via [clockProvider] and
/// [timezoneLocationProvider] so tests can pin them to a fixed instant.
library;

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/scheduling_planner.dart';
import 'package:wake/state/group_list_provider.dart';

part 'next_alarm_provider.g.dart';

/// The soonest upcoming alarm across all armed [AlarmGroup]s.
///
/// This is the value type powering the Home "NEXT IN" indicator.
/// Both [fireAtUtc] and [groupId] are always present; [label] is the individual
/// [Alarm.label] (null when the alarm has no label).
class NextAlarm {
  const NextAlarm({
    required this.fireAtUtc,
    required this.groupId,
    this.label,
  });

  /// Absolute fire instant in UTC.
  final DateTime fireAtUtc;

  /// The owning [AlarmGroup.id].
  final String groupId;

  /// The [Alarm.label] of the soonest alarm, or null if none is set.
  final String? label;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NextAlarm &&
          fireAtUtc == other.fireAtUtc &&
          groupId == other.groupId &&
          label == other.label;

  @override
  int get hashCode => Object.hash(fireAtUtc, groupId, label);

  @override
  String toString() =>
      'NextAlarm(fireAtUtc: $fireAtUtc, groupId: $groupId, label: $label)';
}

/// Returns a factory for the current wall-clock instant.
///
/// Defaults to [DateTime.now]. Override in tests with a fixed lambda:
/// ```dart
/// clockProvider.overrideWith((ref) => () => DateTime(2026, 1, 15, 6, 0))
/// ```
@riverpod
DateTime Function() clock(Ref ref) => DateTime.now;

/// Returns a factory for the current timezone [tz.Location].
///
/// Defaults to `() => tz.local`. Override in tests with a known location:
/// ```dart
/// timezoneLocationProvider.overrideWith((ref) => () => tz.getLocation('UTC'))
/// ```
@riverpod
tz.Location Function() timezoneLocation(Ref ref) =>
    () => tz.local;

/// The soonest [NextAlarm] across all enabled groups, or null when no group
/// is armed (or the group list is still loading).
///
/// Watches [groupListProvider], [clockProvider], and [timezoneLocationProvider];
/// recomputes whenever any of them changes.
@riverpod
NextAlarm? nextAlarm(Ref ref) {
  final groupsAsync = ref.watch(groupListProvider);
  final groups = switch (groupsAsync) {
    AsyncData(:final value) => value,
    _ => null,
  };
  if (groups == null) return null;

  final getNow = ref.watch(clockProvider);
  final getLocation = ref.watch(timezoneLocationProvider);

  final now = getNow();
  final location = getLocation();
  final tzNow = tz.TZDateTime.from(now, location);

  NextAlarm? soonest;

  for (final group in groups) {
    if (!group.enabled) continue;

    final plan = planGroup(group, location: location, now: tzNow);
    for (final scheduled in plan) {
      if (soonest == null ||
          scheduled.fireAtUtc.isBefore(soonest.fireAtUtc)) {
        final alarm = group.alarms.firstWhere(
          (a) => a.id == scheduled.alarmId,
          orElse: () => group.alarms.first,
        );
        soonest = NextAlarm(
          fireAtUtc: scheduled.fireAtUtc,
          groupId: group.id,
          label: alarm.label,
        );
      }
    }
  }

  return soonest;
}
