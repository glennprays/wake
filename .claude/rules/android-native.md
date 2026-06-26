---
description: Android manifest, permissions, and reliability rules for Wake
paths:
  - "android/**"
---

# Android native rules (Wake — make-or-break)

Touching anything under `android/` means you are in the reliability layer. Honor
`build-spec.md` §6 and the research findings.

## Required manifest permissions
`USE_EXACT_ALARM` (auto-grants for alarm apps — primary) + `SCHEDULE_EXACT_ALARM`
(fallback + runtime check), `USE_FULL_SCREEN_INTENT`, `POST_NOTIFICATIONS`,
`RECEIVE_BOOT_COMPLETED`, `FOREGROUND_SERVICE` + the declared FGS type
(`FOREGROUND_SERVICE_SYSTEM_EXEMPTED` preferred, or `FOREGROUND_SERVICE_MEDIA_PLAYBACK`),
`VIBRATE`, `WAKE_LOCK`, and `CAMERA` **only if** scan dismiss is built (requested lazily,
not at install).

## Scheduling
- Use `setAlarmClock()` semantics — Doze-exempt, non-coalesced (`FLAG_STANDALONE` +
  `FLAG_WAKE_FROM_IDLE`), visible in the system alarm UI.
- One exact alarm per chain step, distinct request codes (staggered alarms must not merge).
- Snooze schedules a new exact instance and cancels the prior PendingIntent (no double-ring).

## Ring experience
- Foreground service holds the alarm; full-screen-intent notification surfaces the UI.
- The ring Activity declares `android:showWhenLocked="true"` and `android:turnScreenOn="true"`.
- Start `startForeground()` promptly on fire (exact-alarm fire grants a temporary
  background-start allowlist — don't defer).

## Boot / re-arm
- Re-schedule all enabled groups from persistence on `BOOT_COMPLETED`,
  `MY_PACKAGE_REPLACED`, `TIMEZONE_CHANGED`, `TIME_SET`, `DATE_CHANGED`. Idempotent, keyed
  by stable `osAlarmId`. Do NOT start a `mediaPlayback` FGS directly from the boot receiver
  (Android 15) — only re-arm `AlarmManager`.

## Permissions UX (Play-compliant)
- Check `canScheduleExactAlarms()`; if off, route to the system setting and block arming.
- Do **not** auto-prompt `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`; route to the
  battery-optimization settings list. Surface OEM autostart screens via onboarding.

## Build
Pin AGP carefully (avoid 8.6/8.7 with just_audio; watch `alarm` AGP 9 support). minSdk 23.
Play Console declarations needed (tracked for showcase even if unpublished): exact-alarm
policy justification, full-screen-intent declaration, FGS-type declaration.
