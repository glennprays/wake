/// Chain-position helper for the ringing screen.
///
/// Pure Dart — no Flutter, no OS, no async. Powers the "alarm 2 of 10 · next
/// 06:13" copy on the Dawn ringing screen.
library;

import 'package:wake/models/alarm_models.dart';

// ─── Value type ───────────────────────────────────────────────────────────────

/// The firing alarm's position in the sorted alarm chain.
///
/// Produced by [ringPositionFor]; consumed by the ringing screen and the
/// ringing controller.
class RingPosition {
  const RingPosition({
    required this.index1Based,
    required this.total,
    this.nextAlarm,
  });

  /// The firing alarm's 1-based position among all alarms sorted by time.
  /// 1 = first; [total] = last.
  final int index1Based;

  /// Total number of alarms in the chain.
  final int total;

  /// The next-later alarm in the chain, or null if the firing alarm is last.
  /// Powers the "next 06:13" copy.
  final Alarm? nextAlarm;

  @override
  String toString() =>
      'RingPosition($index1Based/$total, next: ${nextAlarm?.id})';
}

// ─── Helper ───────────────────────────────────────────────────────────────────

/// Computes [RingPosition] for [firingAlarmId] within [group].
///
/// Alarms are sorted by [Alarm.timeMinutes] before the position is computed —
/// the input order in [AlarmGroup.alarms] does not matter.
///
/// Throws [ArgumentError] if [firingAlarmId] does not appear in [group].
RingPosition ringPositionFor(AlarmGroup group, String firingAlarmId) {
  final sorted = [...group.alarms]
    ..sort((a, b) => a.timeMinutes.compareTo(b.timeMinutes));

  final idx = sorted.indexWhere((a) => a.id == firingAlarmId);
  if (idx < 0) {
    throw ArgumentError.value(
      firingAlarmId,
      'firingAlarmId',
      'Alarm "$firingAlarmId" not found in group "${group.id}".',
    );
  }

  return RingPosition(
    index1Based: idx + 1,
    total: sorted.length,
    nextAlarm: idx < sorted.length - 1 ? sorted[idx + 1] : null,
  );
}
