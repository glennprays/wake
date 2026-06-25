# Wake — Build Spec

> Engineering brief for Claude Code. A staggered-alarm app: arm a *group* of alarms (6:00, 6:07, 6:13…) that fire in sequence until the user gets up. Visual direction lives in `DESIGN_BRIEF.md`; the locked data model lives in `alarm_models.dart`.

---

## 1. Decisions already locked

- **Platform:** Android-first. **Flutter** (keeps an iOS path open for free later via AlarmKit; nothing here is iOS-specific in Dart).
- **Backend:** none. Fully on-device. This class of app never needs a server.
- **Compliance:** built Play-Store-compliant from day one (exact-alarm + foreground-service done correctly is the same work as doing it sloppily).
- **iOS:** deferred. When wanted, add `flutter_alarmkit` (iOS 26+) behind the same scheduler interface — do not let iOS assumptions leak into the core now.
- **Theme:** dark-first.

---

## 2. Feature set

### Core — this *is* the app
- **Alarm groups** — a named set of staggered alarms (the chain).
- **Group generator** — `start time + interval + count` auto-creates the whole chain. Then every alarm is individually editable (add / remove / nudge). Both modes, one flow.
- **Batch arm/disarm** — one toggle schedules or cancels the entire group.
- **"Stop all remaining"** — from the ringing screen, cancel the rest of today's chain ("I'm up").
- **Independent dismiss** — silencing one alarm does NOT touch the others (default, because each is an independent OS alarm).
- **Reliable firing** — rings over the lock screen with sound + vibration; survives app-kill and device reboot.
- **Edit / delete** groups and individual alarms.

### Strong adds
- **Per-group recurrence** — daily / weekdays / custom days. Empty day-set = one-shot (next occurrence only).
- **Skip-next** — skip the next occurrence without disarming the group.
- **Per-group dismiss mode** — `tap` or `wake-proof`. Wake-proof type: **math**, **shake**, or **scan (QR)**.
- **Snooze** — per-alarm snooze button. Default 5 min, configurable per group. Snooze re-fires *that* alarm once; the chain keeps running underneath.
- **Each-rings duration** — how long a single alarm rings before auto-silencing (default 60s). After it self-silences, the next alarm still fires on schedule.
- **Escalation** — later alarms in the chain ring louder / longer.
- **Custom sound + volume fade-in** per group.
- **Next-alarm indicator** + "test this group now" preview.

### Later / nice-to-have
- Home-screen widget / quick-tile to arm/disarm.
- Multiple profiles (already supported by multiple groups; this is just UX sugar).
- **Export / import config as JSON** (portable backups; user is a dev).
- **Wake stats** — record which alarm in the chain the user actually dismisses on, then suggest tightening the chain toward their real wake time.
- Bedtime reminder.

---

## 3. Data model

The locked model is in `alarm_models.dart`. Summary:

**`AlarmGroup`**
- `id`, `name`, `enabled` (batch arm/disarm)
- `alarms: List<Alarm>` (the chain)
- `repeatDays: Set<Weekday>` (empty ⇒ one-shot)
- `dismissMode: DismissMode` (`tap` | `wakeProof`), `wakeProofType: WakeProofType?` (`math`|`shake`|`qr`)
- `snoozeEnabled`, `snoozeDuration` (default 5 min)
- `ringDuration` (default 60s), `volumeFadeIn`, `escalate`, `soundId`
- `skipDate: DateTime?` (skip one occurrence)
- `createdAt`, `updatedAt`

**`Alarm`** (one step in the chain)
- `id`, `osAlarmId` (unique int handed to the OS scheduler), `time: TimeOfDay`, `label?`, `enabled`, `order`

**To add during build:** `toJson` / `fromJson` (persistence + export/import) and `copyWith` for both classes.

---

## 4. Behavior spec — model → runtime

| User action | What the scheduler does |
|---|---|
| Arm group | Schedule every enabled alarm in the group as its own exact OS alarm (`osAlarmId`), for the next valid occurrence per `repeatDays`. |
| Disarm group | Cancel all of the group's scheduled OS alarms. |
| Alarm fires | Foreground service + full-screen intent → ringing screen over the lock screen; ring for `ringDuration`. |
| Stop (single) | Silence this alarm only. Chain untouched. |
| Stop all remaining | Cancel all of this group's alarms still pending today. |
| Snooze | Schedule a one-shot re-fire at `now + snoozeDuration`. Independent of the chain. |
| Ignored | After `ringDuration`, auto-silence. Next alarm still fires at its own time. Mark as missed (for wake stats), but do **not** cancel the chain. |
| Skip-next | Don't schedule occurrences on `skipDate`; clear `skipDate` after it passes. |
| Reboot | Re-arm all enabled groups from persisted state on `BOOT_COMPLETED`. |

**Edge cases to handle**
- **Snooze overlapping the next chain alarm** (e.g. 6:00 snoozed to 6:05, and 6:07 is next): allowed — both may fire close together. Don't dedupe them; they're intentional.
- **Recurrence rollover:** recompute each alarm's next fire time after it rings (for repeating groups).
- **DST / timezone change:** reschedule on timezone change; wall-clock time wins (6:00 means local 6:00).
- **ID stability:** `osAlarmId` must be stable per alarm across edits so cancels hit the right scheduled alarm; allocate from a persisted counter, guard against int overflow.
- **Duplicate prevention:** re-arming an already-armed group must not double-schedule.

---

## 5. Per-group dismiss modes & their permissions

- **tap** — single STOP button. No extra permission.
- **wake-proof → math** — arithmetic challenge; no extra permission.
- **wake-proof → shake** — accelerometer; needs `sensors_plus`, no runtime permission on Android.
- **wake-proof → scan (QR)** — camera viewfinder, match a stored code; needs **CAMERA** permission, requested lazily the first time a `scan` group is created/triggered, not at install.

---

## 6. Android reliability requirements (the make-or-break part)

- **Scheduling:** `AlarmManager.setAlarmClock()` (preferred — Doze-exempt, highest priority, shows in system alarm UI) or `setExactAndAllowWhileIdle()`. Via the chosen plugin's exact-alarm path.
- **Ring experience:** a **foreground service** holding the alarm + a **full-screen intent** notification to surface the ringing UI over the lock screen.
- **Manifest permissions:** `SCHEDULE_EXACT_ALARM` / `USE_EXACT_ALARM`, `POST_NOTIFICATIONS`, `RECEIVE_BOOT_COMPLETED`, `FOREGROUND_SERVICE` + `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `VIBRATE`, `WAKE_LOCK`, and `CAMERA` (only if scan dismiss is built).
- **Boot re-arm:** `BOOT_COMPLETED` receiver re-schedules all enabled groups from persistence.
- **Battery-optimization exemption:** first-run flow requests it. Aggressive OEMs (Xiaomi/Oppo/Samsung/etc.) kill background apps — surface a short note pointing at dontkillmyapp.com behavior and the exemption toggle.
- **Exact-alarm permission (Android 12+):** check `canScheduleExactAlarms()`; if off, route the user to the system setting and block arming with a clear error until granted.

---

## 7. Suggested packages (not mandates)

- **Alarm engine:** `alarm` (gdelataillade) — wraps foreground service + audio that survives app-kill — or drop to `android_alarm_manager_plus` for full control.
- **Notifications / full-screen intent:** `flutter_local_notifications`.
- **Audio:** `just_audio` or `audioplayers` (looping, fade-in).
- **QR scan:** `mobile_scanner`.
- **Shake:** `sensors_plus`.
- **Permissions:** `permission_handler`.
- **Persistence:** `Hive` (typed, fast) or `shared_preferences` (simple). Hive recommended given groups + chains + stats.
- **State:** `riverpod` or `flutter_bloc` — pick one and keep the scheduler behind a repository so the OS layer is swappable (this is what makes the later iOS/AlarmKit swap clean).

---

## 8. Suggested architecture

Feature-first, with the OS scheduler isolated behind an interface:

```
lib/
  models/                 alarm_models.dart (+ toJson/copyWith)
  data/
    alarm_repository.dart  CRUD + persistence (Hive)
    config_io.dart         JSON export / import
  services/
    alarm_scheduler.dart   <abstract> schedule/cancel/reschedule
    android_scheduler.dart  AlarmManager impl
    (ios_scheduler.dart)    later: AlarmKit impl
    audio_service.dart      looping + fade-in + escalation
    challenge/              math / shake / scan dismiss handlers
  state/                   group list, editor, ringing controllers
  ui/
    home/                  Groups Home + The Cadence
    editor/                Group Editor (generator + sequence)
    ringing/               Dawn ringing screen + challenges
    onboarding/            permissions flow
    widgets/               toggle, day-picker, cadence ladder
  theme/
    tokens.dart            colors, type scale, spacing (from DESIGN_BRIEF)
```

**Why the abstract `alarm_scheduler`:** every platform difference lives in one impl file. Adding iOS later = write `ios_scheduler.dart` against `flutter_alarmkit`; nothing else changes.

---

## 9. Build order (suggested)

1. Models + `toJson`/`copyWith` + Hive repository.
2. `alarm_scheduler` interface + Android impl: arm/disarm a hard-coded group; verify firing over lock screen, survives kill + reboot. **Prove reliability before any UI polish.**
3. Permissions onboarding flow.
4. Groups Home + The Cadence.
5. Group Editor (generator → editable chain → recurrence → settings).
6. Ringing screen (tap dismiss) + snooze + ring-duration + stop-all.
7. Wake-proof challenges (math → shake → scan).
8. Fade-in / escalation / custom sound.
9. JSON export/import.
10. Wake stats + auto-tune suggestion.

---

## 10. Out of scope (for now)

- iOS (deferred — AlarmKit path noted above).
- Cloud sync, accounts, any backend.
- A light theme (optional, low priority).
