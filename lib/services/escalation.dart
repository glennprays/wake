/// Pure escalation curve: later nags in a chain ring louder and longer.
library;

import 'package:wake/models/alarm_models.dart';

/// Ring volume (null = the user's alarm-stream volume) and how long one nag
/// rings before auto-silencing.
typedef RingProfile = ({double? volume, Duration ringDuration});

/// The ring profile for [alarmId] within [group].
///
/// Position `t` runs 0 → 1 across the group's enabled alarms in time order (a
/// single alarm is `t = 1`; an unknown id is `t = 0`). With escalation on,
/// volume ramps 0.6 → 1.0 and the ring duration 1× → 2× of
/// [AlarmGroup.ringDuration].
RingProfile ringProfileFor(AlarmGroup group, String alarmId) {
  if (!group.escalate) {
    return (volume: null, ringDuration: group.ringDuration);
  }
  final chain = group.alarms.where((a) => a.enabled).toList()
    ..sort((a, b) => a.timeMinutes.compareTo(b.timeMinutes));
  final n = chain.length;
  final p = chain.indexWhere((a) => a.id == alarmId);
  final double t = p < 0 ? 0 : (n <= 1 ? 1 : p / (n - 1));
  final seconds = (group.ringDuration.inMilliseconds * (1 + t) / 1000).round();
  return (volume: 0.6 + 0.4 * t, ringDuration: Duration(seconds: seconds));
}
