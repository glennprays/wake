# ADR 0002 — Use the `alarm` package as the Android impl (behind the interface)

**Status:** Accepted · **Date:** 2026-06-25

## Context
The hard part is a foreground service + exact `AlarmManager` scheduling + audio that
survives app-kill + a full-screen intent over the lock screen + reboot re-arm. Building
that from `android_alarm_manager_plus` is weeks of native work; the `alarm` package
(gdelataillade, v5.5.x, actively maintained, MIT) already bundles all of it, including
multiple independent alarms with stable IDs and fade-in.

## Decision
Adopt `alarm` ^5.5.x as the Android implementation **behind** `AlarmScheduler`. Own the
Play Console full-screen-intent + foreground-service-type declarations ourselves. Keep the
staggered-sequence and snooze **orchestration in Dart**, letting the plugin own the native
fire path.

## Consequences
- Faster path to the reliability gate; less native surface to maintain.
- **Documented light-fork option** (non-blocking): guarantee `setAlarmClock` semantics and
  switch the FGS type from `mediaPlayback` to `systemExempted` if review-readiness demands.
- OEM background-kill remains a real risk → mitigated by onboarding (autostart + battery
  settings) and `android-reliability` agent project-memory of OEM quirks.
- Because it sits behind the interface, replacing or forking it never touches app logic.
