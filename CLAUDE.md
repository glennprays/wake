# Wake — staggered multi-alarm Android app

## Overview
On-device Flutter (Android-first, dark-first) alarm app. You arm a *group* of staggered
alarms (6:00, 6:07, 6:13…) — "nags" — that fire in sequence until you actually get up.
No backend, no accounts. iOS is deferred (AlarmKit path kept open behind the scheduler).

- Engineering brief: @build-spec.md
- Visual direction: @DESIGN_BRIEF.md
- Locked data model: `lib/models/alarm_models.dart`
- Architecture decisions: `docs/adr/`

## Tech stack
- **Flutter / Dart.** State: **Riverpod 3** (codegen) — scheduler always behind a repository.
- **Persistence:** `hive_ce` (maintained Hive fork).
- **Alarm engine:** the `alarm` package (gdelataillade) as the Android impl, **behind the
  abstract `AlarmScheduler` interface**. Every platform difference lives in one impl file.
- Supporting: `flutter_local_notifications`, `just_audio` (in-app preview), `permission_handler`,
  `mobile_scanner` (QR), `sensors_plus` (shake), `auto_start_flutter`, `timezone`, `uuid`.

## Commands
- Install deps: `flutter pub get`
- Codegen (Riverpod/Hive): `dart run build_runner build --delete-conflicting-outputs`
- Analyze (run before committing): `flutter analyze`
- Unit/widget tests: `flutter test`
- Integration tests: `flutter test integration_test`
- Run on device: `flutter run`  ·  list devices: `flutter devices`
- Build debug APK: `flutter build apk --debug`

## Conventions
- **TDD where it counts:** write the failing test first for pure logic (models, repository,
  recurrence/next-fire, snooze/skip, scheduling-planner, export/import). `flutter analyze`
  must be clean before every commit.
- **Git:** conventional-commit messages, **one scoped commit per task — never bulk.**
- **The scheduler seam is sacred:** nothing outside `services/*_scheduler.dart` imports an
  OS/platform alarm API. No iOS assumptions in core Dart.
- **Feature-first layout** (see build-spec.md §8). One responsibility per file.
- Models are immutable with `copyWith`; `AlarmGroup`/`Alarm` have `toJson`/`fromJson`.
  `Alarm.time` is stored as minutes-since-midnight.
- `osAlarmId` is stable per alarm across edits (persisted, overflow-guarded counter).
- Request CAMERA lazily — only when a `scan` dismiss group is created/triggered.
- **Voice:** name by action (Arm/Disarm/Stop/Snooze 5/Stop all remaining), sentence case,
  no exclamation marks, no emoji. Errors point at the fix.

## Android reliability (make-or-break — see build-spec.md §6 + .claude/rules/android-native.md)
`setAlarmClock()` semantics; foreground service + full-screen intent over the lock screen;
re-arm on `BOOT_COMPLETED`/`TIMEZONE_CHANGED`/`MY_PACKAGE_REPLACED`; check
`canScheduleExactAlarms()` and **block arming** until granted; do not auto-prompt the
battery-optimization exemption. Prove reliability on a physical device before any UI polish.

## Workflow (Superpowers + role agents)
Specs → `docs/superpowers/specs/`. Plans → `docs/superpowers/plans/`.
New feature = `brainstorming` → `writing-plans` → `subagent-driven-development`.
Roles: `implementor` (app logic), `ui-ux` (widgets/screens/theme), `android-reliability`
(scheduling/native firing), `reviewer` (read-only), `tester` (runs suites), `debugger`.
Deep guidance is path-scoped in `.claude/rules/` (loads when you touch matching files).
