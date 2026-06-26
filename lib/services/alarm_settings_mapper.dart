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
import 'package:alarm/alarm.dart' hide Alarm;
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/scheduling_planner.dart';

/// Sound ids that have a bundled audio asset under `assets/sounds/`.
///
/// Empty until custom-sound assets land (build-order step 8). While empty,
/// every group falls back to the device's default alarm sound (a null
/// [AlarmSettings.assetAudioPath]), which keeps the device gate runnable with
/// no audio assets present. Add ids here (and the files + pubspec entry) when
/// custom sounds ship.
const Set<String> bundledSoundIds = {};

/// Resolves a group [soundId] to a bundled asset path, or null for the device
/// default alarm sound.
///
/// Pure and total: unknown / not-yet-bundled ids return null rather than a path
/// to a missing asset (which would fail to play on device).
String? resolveSoundAsset(String soundId) =>
    bundledSoundIds.contains(soundId) ? 'assets/sounds/$soundId.mp3' : null;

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
/// Carries the reliability-critical flags: full-screen intent (lock-screen ring
/// UI), vibration, looping audio, fade-in from [AlarmGroup.volumeFadeIn] on the
/// alarm volume stream, and a warning-on-kill notification. `loopAudio: true`
/// rings until stopped — the per-alarm `ringDuration` auto-silence is timer
/// orchestration on the ring stream (later phase), not an [AlarmSettings] field.
///
/// `androidStopAlarmOnTermination: false` is deliberate: swiping Wake out of
/// recents must NOT silence a ringing wake-up alarm (anti-oversleep). Verify on
/// device (swipe-away keeps ringing).
///
/// Escalation ([AlarmGroup.escalate], louder/longer later alarms) is deferred to
/// build-order step 8 — the per-step volume scaling needs chain position and is
/// not expressed here yet.
AlarmSettings toAlarmSettings(ScheduledAlarm scheduled, AlarmGroup group) {
  return AlarmSettings(
    id: scheduled.osAlarmId,
    // fireAtUtc is an absolute instant; .toLocal() keeps the same instant while
    // matching the local-time comparison the plugin uses internally.
    dateTime: scheduled.fireAtUtc.toLocal(),
    assetAudioPath: resolveSoundAsset(group.soundId),
    loopAudio: true,
    vibrate: true,
    warningNotificationOnKill: true,
    androidFullScreenIntent: true,
    androidStopAlarmOnTermination: false,
    volumeSettings: _volumeSettingsFor(group),
    notificationSettings: _notificationSettingsFor(group),
    payload: group.id,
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

VolumeSettings _volumeSettingsFor(AlarmGroup group) {
  final fade = group.volumeFadeIn;
  // Null volume = ramp to / use the current system alarm volume. With fade the
  // alarm eases in from silence to the user's alarm-stream level.
  if (fade > Duration.zero) {
    return VolumeSettings.fade(fadeDuration: fade);
  }
  return const VolumeSettings.fixed();
}

NotificationSettings _notificationSettingsFor(AlarmGroup group) {
  return NotificationSettings(
    title: group.name,
    body: 'Wake up',
    stopButton: 'Stop',
  );
}
