/// Pure mapping: a planned OS alarm (+ its owning group's ring settings) → the
/// `alarm` package's [AlarmSettings] (ADR 0002).
///
/// This is the one host-testable slice of the Android scheduler: it is pure and
/// deterministic, so the chain/snooze/volume/notification translation can be
/// asserted without a device. The impure `Alarm.set`/`Alarm.stop` plugin calls
/// (method-channel) stay a thin shell in `android_scheduler.dart`.
library;

// The `alarm` package exports its own `Alarm`; hide it so the model's `Alarm`
// (used in [toSnoozeAlarmSettings]) wins. We only need its settings classes.
import 'dart:convert';

import 'package:alarm/alarm.dart' hide Alarm;
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/escalation.dart';
import 'package:wake/services/scheduling_planner.dart';
import 'package:wake/services/sound_catalog.dart';

/// Reserved request code for "test this group now". Never allocated to a chain
/// alarm in practice (the counter would have to reach int max) and kept out of
/// orphan cleanup by the scheduler.
const int testOsAlarmId = 0x7FFFFFFF;

/// Encodes the ring payload the plugin hands back when the alarm fires: which
/// group and chain alarm it belongs to, and whether it is a test ring.
String encodeRingPayload({
  required String groupId,
  required String alarmId,
  bool isTest = false,
}) => jsonEncode({'g': groupId, 'a': alarmId, 't': isTest});

/// Inverse of [encodeRingPayload]; null for anything this build did not write.
({String groupId, String alarmId, bool isTest})? decodeRingPayload(
  String? payload,
) {
  if (payload == null) return null;
  final Object? decoded;
  try {
    decoded = jsonDecode(payload);
  } on FormatException {
    return null;
  }
  if (decoded is! Map<String, dynamic>) return null;
  final g = decoded['g'];
  final a = decoded['a'];
  if (g is! String || a is! String) return null;
  return (groupId: g, alarmId: a, isTest: decoded['t'] == true);
}

/// Maps a chain alarm's stable [osAlarmId] to the request code used for its
/// one-shot snooze re-fire.
///
/// Snooze ids occupy the **negative** id space so they can never collide with a
/// chain alarm's positive [Alarm.osAlarmId] (allocated from a counter starting
/// at 1). The mapping is injective and stays inside the `alarm` package's
/// allowed range (it rejects 0, -1, and anything outside 32-bit signed):
///
/// - `osAlarmId == 1`            → `-2`
/// - `osAlarmId == 2^31 - 1`     → `-2^31` (the int min, which the package allows)
///
/// Because snooze ids are derived (not freshly allocated), re-snoozing the same
/// alarm reuses the same id, so the new schedule replaces the prior snooze —
/// satisfying "cancel any prior snooze so it never double-rings" (build-spec §4).
int snoozeIdFor(int osAlarmId) {
  assert(osAlarmId >= 1, 'osAlarmId must be a positive request code');
  return -osAlarmId - 1;
}

/// Inverse of [snoozeIdFor]: recovers the chain [Alarm.osAlarmId] from a snooze
/// request code. Lets the ring handler trace a ringing snooze back to its chain
/// alarm.
int osAlarmIdFromSnoozeId(int snoozeId) {
  assert(snoozeId <= -2, 'not a snooze request code');
  return -snoozeId - 1;
}

/// Builds the `alarm` package settings for one [scheduled] chain step.
///
/// Carries the reliability-critical flags: `setAlarmClock` scheduling,
/// full-screen intent (lock-screen ring UI), vibration, looping audio, fade-in
/// from [AlarmGroup.volumeFadeIn], escalation volume ([ringProfileFor]) and a
/// warning-on-kill notification. The per-nag `ringDuration` auto-silence is
/// timer orchestration in the ringing controller, not an [AlarmSettings] field.
///
/// `allowAlarmOverlap` / `allowSameSecondScheduling` keep every nag: without
/// them the plugin drops an alarm that fires while another rings, or replaces
/// alarms sharing a second.
///
/// `androidStopAlarmOnTermination: false` is deliberate: swiping Wake out of
/// recents must NOT silence a ringing wake-up alarm (anti-oversleep).
///
/// Wake-proof groups get no notification Stop action and survive a swipe, so
/// they can only be stopped through the challenge.
AlarmSettings toAlarmSettings(ScheduledAlarm scheduled, AlarmGroup group) {
  return AlarmSettings(
    id: scheduled.osAlarmId,
    // fireAtUtc is an absolute instant; .toLocal() keeps the same instant while
    // matching the local-time comparison the plugin uses internally.
    dateTime: scheduled.fireAtUtc.toLocal(),
    assetAudioPath: alarmAudioPath(group.soundId),
    loopAudio: true,
    vibrate: true,
    warningNotificationOnKill: true,
    androidFullScreenIntent: true,
    androidStopAlarmOnTermination: false,
    allowAlarmOverlap: true,
    allowSameSecondScheduling: true,
    androidAlarmClock: true,
    volumeSettings: _volumeSettingsFor(group, scheduled.alarmId),
    notificationSettings: _notificationSettingsFor(group, scheduled.alarmId),
    payload: encodeRingPayload(
      groupId: scheduled.groupId,
      alarmId: scheduled.alarmId,
    ),
  );
}

/// Builds the "test this group now" ring: the group's first enabled alarm,
/// under [testOsAlarmId], firing at [fireAt], with a test payload.
AlarmSettings toTestAlarmSettings(
  AlarmGroup group, {
  required DateTime fireAt,
}) {
  final first =
      (group.alarms.where((a) => a.enabled).toList()
            ..sort((a, b) => a.timeMinutes.compareTo(b.timeMinutes)))
          .first;
  final settings = toAlarmSettings(
    ScheduledAlarm(
      osAlarmId: testOsAlarmId,
      fireAtUtc: fireAt.toUtc(),
      groupId: group.id,
      alarmId: first.id,
    ),
    group,
  );
  return settings.copyWith(
    payload: () =>
        encodeRingPayload(groupId: group.id, alarmId: first.id, isTest: true),
  );
}

/// Builds the settings for a one-shot snooze re-fire of [alarm] at [fireAt].
///
/// Reuses [toAlarmSettings] for all ring behavior, swapping in the negative
/// snooze id ([snoozeIdFor]) and the snooze fire instant so the chain alarm's
/// own schedule is untouched.
AlarmSettings toSnoozeAlarmSettings(
  Alarm alarm,
  AlarmGroup group, {
  required DateTime fireAt,
}) {
  final scheduled = ScheduledAlarm(
    osAlarmId: snoozeIdFor(alarm.osAlarmId),
    fireAtUtc: fireAt.toUtc(),
    groupId: group.id,
    alarmId: alarm.id,
  );
  return toAlarmSettings(scheduled, group);
}

VolumeSettings _volumeSettingsFor(AlarmGroup group, String alarmId) {
  final fade = group.volumeFadeIn;
  // Null volume = the user's alarm-stream level; escalation sets an explicit
  // level, which the plugin restores afterwards.
  final volume = ringProfileFor(group, alarmId).volume;
  if (fade > Duration.zero) {
    return VolumeSettings.fade(fadeDuration: fade, volume: volume);
  }
  return VolumeSettings.fixed(volume: volume);
}

NotificationSettings _notificationSettingsFor(AlarmGroup group, String alarmId) {
  final wakeProof = group.dismissMode == DismissMode.wakeProof;
  String? label;
  for (final a in group.alarms) {
    if (a.id == alarmId) label = a.label;
  }
  return NotificationSettings(
    title: group.name,
    body: label ?? 'Time to get up',
    stopButton: wakeProof ? null : 'Stop',
    androidStopAlarmOnDismiss: !wakeProof,
    // res/drawable/ic_stat_wake.xml: the ladder as a status-bar glyph.
    icon: 'ic_stat_wake',
  );
}
