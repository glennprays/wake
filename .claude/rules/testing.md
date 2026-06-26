---
description: Testing strategy for Wake — TDD where it counts
paths:
  - "test/**"
  - "integration_test/**"
---

# Testing rules (Wake)

**Strategy: TDD where it counts.** Pure logic is test-first; OS-level firing is proven on
a device.

## Unit / widget tests (`flutter test`) — write the test first
Cover the logic that does not need a device:
- Model `toJson`/`fromJson` round-trip and `copyWith` for `AlarmGroup` + `Alarm`.
- Repository CRUD and **`osAlarmId` stability** across add/remove/edit.
- Recurrence next-fire: daily, weekdays, custom day-sets, empty (one-shot), occurrence
  rollover after firing, and DST transitions (wall-clock wins).
- Skip-next: no occurrence on `skipDate`; cleared after it passes.
- Snooze re-fire timing; independent of the chain.
- Scheduling-planner: group → (osAlarmId, fireTime) list with duplicate-prevention
  (re-arming an armed group does not double-schedule).
- JSON export/import round-trip.

## Widget-test gotcha — never use real Hive in the fakeAsync zone
`testWidgets` runs in a fakeAsync zone where Hive's native file I/O never
completes — `Box.put()`/box teardown hang until the test timeout (~10 min). For
ANY test that pumps widgets or drives a controller that writes, inject the shared
`InMemoryAlarmRepository` (`test/support/in_memory_alarm_repository.dart`) via a
`ProviderScope` `alarmRepositoryProvider.overrideWith(...)` — never a temp-dir
Hive repo. A real Hive repo is only for the repository's own unit tests (no
widgets) and golden tests that wrap I/O in `tester.runAsync`.

## Integration tests (`integration_test/`)
Arm → home-state reflects the chain; editor generator produces the expected sequence.
Run on emulator.

## Device reliability checklist (manual — the real gate, physical device)
Rings over lock screen with sound+vibration at the exact minute · STOP one → chain
continues · snooze re-fires once while chain runs · ignore → auto-silence after
`ringDuration`, next still fires · **force-stop** → next still fires · **reboot** →
re-armed · exact-alarm permission off → arming blocked with a fix-pointing error · OEM
matrix (Xiaomi/MIUI, Samsung, Oppo/Vivo) with force-stop + reboot.

## Discipline
`flutter analyze` clean before commit. Never mark work done on failing or unrun tests —
paste the real summary line.
