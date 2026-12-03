# Device reliability checklist — Wake (the real gate)

> Reliability is proven on a **physical device**, not on host tests
> (`build-spec.md` §6, `.claude/rules/testing.md`, ADR 0003). Everything below is
> **unverified until this checklist passes on hardware**. Host tests only cover
> the pure planner/mapper/permission logic — the actual firing, lock-screen ring,
> Doze survival, kill/reboot re-arm, and OEM behavior must be confirmed here.

App id: `dev.glennpray.wake.alarmclock` · FGS type at runtime: `mediaPlayback` (the `alarm`
plugin's `AlarmService`) · Ring host: `MainActivity` (`showWhenLocked` +
`turnScreenOn`) launched by the full-screen intent.

---

## 0. Preconditions (one-time)

The Android SDK is **not** installed in the current environment — install it
before any of this runs (`flutter build`/`run` invoke gradle + the Android
toolchain and will fail without it).

```bash
# Confirm toolchain is healthy and a real device (not an emulator) is attached.
flutter doctor -v          # Android toolchain section must be all green
flutter devices            # the physical device must be listed

# Build + install the debug app on the connected device.
flutter pub get
flutter build apk --debug
flutter install            # or: flutter run  (keeps logs attached)

# Live native logs while testing (alarm fire, FGS, FSI, boot receiver):
adb logcat | grep -iE "alarm|AlarmService|BootReceiver|wake|FullScreen"
```

Grant on first launch: **Notifications** (Android 13+) and **Alarms & reminders**
(Android 12+). Leave battery optimization at the OEM default — do **not** add the
ignore-battery-optimizations exemption automatically (Play-compliance, ADR 0003).

For each scenario: set the wall-clock fire time ~2 min out, lock the device, and
put it in your pocket / wait through Doze where noted.

---

## 1. Rings over the lock screen, exact minute, sound + vibration

1. Arm a one-shot group with one alarm ~2 min out.
2. Press power to **lock** the screen. Wait.

**Pass:** at the exact minute the screen **turns on by itself**, the ring UI shows
**over the lock screen** (no unlock needed), audio plays on the **alarm stream**
and **fades in**, and the device **vibrates**. A full-screen-intent notification is
present in the shade.

## 2. STOP one → the rest of the chain continues

1. Arm a staggered group: 3 alarms at +2, +4, +6 min (one OS alarm per step,
   distinct `osAlarmId`).
2. When the first rings, **STOP** it.

**Pass:** only that alarm silences; the +4 and +6 alarms still fire at their own
minutes (independent dismiss — they are independent OS alarms).

## 3. Snooze re-fires once, chain keeps running underneath

1. Arm a group with snooze enabled (5 min) and alarms at +2 and +4 min.
2. When the +2 alarm rings, hit **Snooze**.

**Pass:** the +4 alarm still fires at +4; the snoozed alarm re-fires once at
+2 → +7 (now+snooze). Snoozing again before it fires must **not** produce a double
ring (prior snooze cancelled — negative snooze id reused). Snooze overlapping the
next chain alarm is allowed (both may ring close together — intentional).

## 4. Ignore → auto-silence after `ringDuration`, next still fires

1. Arm a group (`ringDuration` 60 s) with alarms at +2 and +4 min.
2. Let the +2 alarm ring and **do nothing**.

**Pass:** it auto-silences after `ringDuration` (~60 s) and is marked missed; the
+4 alarm still fires on schedule. (Auto-silence is ring-stream timer orchestration,
a later phase — confirm once that lands; until then the alarm loops until stopped.)

## 5. Force-stop → the next alarm still fires

1. Arm a group with an alarm ~2 min out.
2. Force-stop the app, then wait for the fire minute:

```bash
adb shell am force-stop dev.glennpray.wake.alarmclock
```

**Pass:** the alarm still rings (AlarmManager fires independently of the process;
the plugin's foreground service starts on fire).

## 6. Swipe-away does not silence a ringing alarm

1. Let an alarm ring. Swipe Wake out of the recents list mid-ring.

**Pass:** the alarm **keeps ringing** (`androidStopAlarmOnTermination = false` —
deliberate anti-oversleep choice). If it silences, that flag regressed.

## 7. Reboot → all enabled groups re-armed

1. Arm a group with an alarm ~3–4 min out.
2. Reboot and **do not open the app**:

```bash
adb reboot
# (re-attach logs after boot; do NOT open Wake)
adb logcat | grep -iE "BootReceiver|alarm"
```

**Pass:** the alarm still rings after reboot without launching the app (the
plugin's `BootReceiver` + persisted state re-arm; keyed by `osAlarmId`, no
double-schedule). Confirm only **one** ring per alarm (idempotent re-arm).

## 8. Exact-alarm permission off → arming is blocked

1. Settings → Apps → Wake → **Alarms & reminders** → turn **off**.
2. Try to arm a group.

**Pass:** arming is **blocked** with the fix-pointing error
("Exact alarms are off. Turn on \"Alarms & reminders\"…") and **no** OS alarm is
scheduled. Tapping the fix routes to the system Alarms-&-reminders page. Re-granting
and arming again works. Revoking while armed degrades gracefully (no crash); the
re-arm path no-ops until re-granted.

---

## 9. OEM matrix (run §5 force-stop + §7 reboot on each)

Aggressive OEMs kill background apps and gate autostart (dontkillmyapp.com). For
each device, enable **Autostart** for Wake via onboarding, then re-run force-stop
(§5) and reboot (§7). Record findings (per-OEM screen paths, whether autostart was
required, any extra battery toggle) to the `android-reliability` agent memory.

| OEM / skin            | Autostart needed? | Force-stop fires? | Reboot re-arms? | Notes |
| --------------------- | ----------------- | ----------------- | --------------- | ----- |
| Xiaomi / MIUI / HyperOS |                 |                   |                 |       |
| Samsung / One UI      |                   |                   |                 |       |
| Oppo / Vivo / ColorOS |                   |                   |                 |       |

## 10. DST / timezone change

1. Arm a 06:00 alarm. Change the device timezone (or set the clock across a DST
   boundary).

**Pass:** the alarm still fires at local **06:00** (wall-clock wins). Re-arm runs
on `TIMEZONE_CHANGED`/`TIME_SET`/`DATE_CHANGED` and recomputes against the new zone.

---

## Play Console declarations (track even while unpublished — ADR 0003)

- **Exact alarm** — `USE_EXACT_ALARM` policy: declare Wake is a genuine alarm app
  whose core function requires exact alarms; `SCHEDULE_EXACT_ALARM` is the fallback.
- **Full-screen intent** — `USE_FULL_SCREEN_INTENT` declaration: used only for the
  alarm ringing UI over the lock screen (alarm category).
- **Foreground service type** — declare `mediaPlayback` (the plugin's `AlarmService`
  type) with justification = alarm playback. If the light-fork to `systemExempted`
  ships (ADR 0002/0003), update this declaration.
- **Notifications** — `POST_NOTIFICATIONS` runtime permission rationale.
- Battery optimization is **not** auto-prompted; OEM autostart/battery screens are
  surfaced via onboarding only.

## Gate sign-off

The reliability gate **passes** only when §1–§8 + §10 pass on at least one device
**and** the §9 OEM matrix is filled in. Do not claim the gate passed from host tests
alone.
