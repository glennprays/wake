# Deferred work & parked decisions

What's intentionally not done in the current branch, and why. The host-buildable
app (all screens, scheduler logic + native impl, state, challenges, audio, export/
import) is complete and green; the items below are either hardware-gated, out of
the agreed milestone, or small decisions left to the owner.

## Hardware-gated (needs Android Studio/SDK + a physical device)
- **Device reliability gate** — execute `docs/device-reliability-checklist.md`:
  rings over lock screen, survives app-kill + reboot, OEM matrix (Xiaomi/Samsung/
  Oppo), exact-alarm-off blocks arming. The make-or-break proof.
- **Native timezone/boot bridge** — a Kotlin `BroadcastReceiver` for
  `TIMEZONE_CHANGED`/`TIME_SET`/`DATE_CHANGED`/`MY_PACKAGE_REPLACED` → method
  channel → `AndroidAlarmScheduler.rearmAllFromRepository()` (the Dart recompute
  path already exists). Without it, the `alarm` plugin re-arms at the original
  stored instant on boot — correct for same-zone, but DST/tz shifts need the
  recompute. Highest-priority device follow-up.
- **Native-fire → `present()` bridge** — the platform alarm-fire callback that
  routes a fired `osAlarmId` to `RingingController.present(...)` is still
  deferred (needs the `alarm` plugin's ring-stream wired to the controller). The
  scheduler *seam* is now complete on the silence side: `AlarmScheduler.stop(int
  osAlarmId)` exists and `RingingController.stop()`/`snooze()` call it so the
  foreground-service audio is actually stopped on dismiss/snooze. What remains is
  the inbound fire→`present()` wiring, not the outbound silence.
- **FGS type** — currently `mediaPlayback` (the plugin default). `systemExempted`
  is the semantically-correct type for an alarm app (ADR 0003) but needs a
  documented light-fork of the plugin's service.
- **Battery-optimization route** — onboarding currently uses
  `permission_handler.openAppSettings()`; the ideal is
  `ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS` via `android_intent_plus` (not yet
  a dependency). Both are Play-compliant (no auto-prompt exemption dialog).

## Parked product decisions (owner)
- **QR specific-code matching** — the scan challenge currently dismisses on ANY
  successful scan. Matching a per-group stored code needs a small model change:
  add `AlarmGroup.scanCode: String?` (serialize in toJson/fromJson; an editor field
  to set it; `checkScanCode(expected, scanned)` already exists). Deferred to keep
  the data model locked. **Owner chose: keep any-scan for now.**

## Out of the agreed milestone (Full Core + Strong adds)
- **Wake stats + auto-tune** — record which alarm in the chain the user dismisses
  on, suggest tightening. The `missed`/`snoozed` session flags are already emitted
  by the ringing controller as the data source.
- **Home runtime-state chips** — the design's `stopped-one` ("06:00 stopped — chain
  still armed"), `snoozed`, `skipped-tomorrow`, `missed` Home states are
  runtime/device-driven (they depend on a live alarm-fire session); the core Home
  states (armed / empty / next-alarm) are built.
- **Home-screen widget / quick-tile**, **bedtime reminder**, **iOS/AlarmKit**
  (the abstract `AlarmScheduler` seam keeps the iOS path to one new impl file),
  **light theme**.

## Minor polish notes
- `dawn_chorus.mp3` is the full ~8-min Freesound recording (8.6 MB); trim to a
  short seamless loop before any release.
- Editor `save()` on a NEW group re-allocates `osAlarmId`s that `generateSequence`
  already allocated — harmless (storage stays self-consistent) but wastes counter
  ids; have `addGroup` skip re-allocation when ids are already set.
- Shake threshold (15.0 m/s²) and `requiredShakes` (10) should be validated on real
  hardware; both are public constants, easy to tune or expose as a setting.
