# ADR 0003 — `setAlarmClock` semantics, `USE_EXACT_ALARM`, FSI, and FGS type

**Status:** Accepted · **Date:** 2026-06-25

## Context
Android has tightened exact alarms, full-screen intents, and foreground services
(12 → 14 → 15). A staggered alarm app must fire at the exact minute, over the lock screen,
through Doze, and stay Play-compliant.

## Decision
- **Ring uses `setAlarmClock()` semantics** — Doze-exempt, `FLAG_STANDALONE` +
  `FLAG_WAKE_FROM_IDLE`, shown in the system alarm UI. Not `setExactAndAllowWhileIdle`
  (throttled ~once/9 min, batched). One exact alarm per chain step, distinct request codes.
- **Exact-alarm permission:** declare `USE_EXACT_ALARM` (auto-grants for genuine alarm
  apps) with `SCHEDULE_EXACT_ALARM` as fallback + `canScheduleExactAlarms()` runtime check
  that **blocks arming** until granted; subscribe to the permission-state-changed broadcast.
- **Full-screen intent:** Wake qualifies (alarm category) → `USE_FULL_SCREEN_INTENT`
  auto-grants; complete the Play Console FSI declaration. Ring Activity sets
  `showWhenLocked` + `turnScreenOn`.
- **Foreground service type:** prefer `systemExempted` (docs list exact-alarm holders as
  eligible); `mediaPlayback` (what the plugin uses) is acceptable since audio plays.
  Declare the chosen type in Play Console.
- **Battery:** never auto-prompt `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` (Play-non-compliant)
  — route to the settings list instead.

## Consequences
Most resilient firing path; Play-review-ready even though we are not publishing now (the
showcase demonstrates it done correctly). Re-verify package/AGP/permission behavior at pin
time as the platform moves.
