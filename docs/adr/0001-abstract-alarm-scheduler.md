# ADR 0001 — Abstract `AlarmScheduler` interface isolates the OS layer

**Status:** Accepted · **Date:** 2026-06-25

## Context
Wake is Android-first but wants a free iOS path later (AlarmKit, iOS 26+). The OS alarm APIs
differ wildly between platforms, and the make-or-break reliability code is Android-specific.

## Decision
Define an abstract `AlarmScheduler` interface in `lib/services/alarm_scheduler.dart`
(`arm`, `disarm`, `rearmAll`, `snooze`, `stopAllRemaining`). `rearmAll(List<AlarmGroup>)`
is the single idempotent boot/timezone re-arm entry point. The Android implementation
(`android_scheduler.dart`) is the only place that imports OS/platform alarm APIs. App
logic, state, and UI depend on the interface, never the impl. iOS later = add
`ios_scheduler.dart`; nothing else changes.

## Consequences
- Pure scheduling **decision** logic (recurrence, next-fire, duplicate-prevention,
  snooze/skip) is extracted into plain Dart and unit-tested without a device.
- A lint/review rule forbids OS imports outside `services/*_scheduler.dart`.
- One file to swap per platform; the rest of the app is platform-agnostic.
