# Wake — Foundation & Core Design Spec

**Date:** 2026-06-25 · **Status:** Approved (brainstorming → plan) · **Milestone:** Full Core + Strong adds

This is the committed design spec for the Superpowers `writing-plans` → `subagent-driven-development`
flow. It summarizes and points at the canonical sources rather than duplicating them:
- Feature/behavior/edge-case brief: `@build-spec.md`
- Visual source of truth: `@DESIGN_BRIEF.md`
- Architecture decisions: `docs/adr/0001`…`0005`

## Vision
A staggered multi-alarm app: arm a *group* of alarms (6:00, 6:07, 6:13…) that fire in
sequence — "nags" — until the user gets up. On-device, Android-first, dark-first. Built as
a **portfolio/showcase**, so the abstract OS-scheduler architecture and high-fidelity
design are first-class goals alongside shipping.

## Scope (this milestone)
**In:** alarm groups + chains; generator (start/interval/count) + individually editable
chain; batch arm/disarm; reliable firing over the lock screen (sound+vibration, survives
kill+reboot); independent dismiss; stop-all-remaining; per-group recurrence + skip-next;
per-group dismiss mode (tap / wake-proof math|shake|scan); snooze; each-rings duration;
escalation; custom sound + fade-in; next-alarm indicator + test-now; JSON export/import;
permissions onboarding.

**Deferred:** wake-stats + auto-tune, home-screen widget/quick-tile, bedtime reminder,
iOS/AlarmKit, light theme.

## Locked decisions
Portfolio/showcase bar · high-fidelity pragmatic design · TDD where it counts · verify on
emulator + physical device · Riverpod 3 (codegen) · hive_ce · `alarm` pkg behind abstract
`AlarmScheduler` · Cadence **Ladder** home · full-screen sound picker · CC0 sourced wake
tones · conventional commits, one scoped commit per task (never bulk).

## Architecture
Feature-first (`build-spec.md` §8). The OS scheduler is isolated behind `AlarmScheduler`
(ADR 0001); the `alarm` package is the Android impl (ADR 0002); reliability follows
`setAlarmClock`/`USE_EXACT_ALARM`/FSI/FGS rules (ADR 0003). Pure decision logic
(recurrence, scheduling-planner, snooze/skip) is extracted and unit-tested.

## Global Constraints (copied verbatim into every plan)
1. Reliability non-negotiables — `build-spec.md` §6 and `.claude/rules/android-native.md`.
2. The scheduler seam — nothing outside `services/*_scheduler.dart` imports an OS alarm API.
3. `osAlarmId` stable per alarm across edits; idempotent re-arm; no double-scheduling.
4. TDD for pure logic; `flutter analyze` clean before commit.
5. Conventional-commit, one scoped commit per task — never bulk.
6. Design voice — name by action, sentence case, no exclamation/emoji; errors point at the fix.
7. Reduced-motion is first-class; tokens from `lib/theme/tokens.dart`, never hardcoded hex.

## Verification
Unit/widget TDD (models, repo, recurrence, snooze/skip, planner, export/import) +
integration tests (emulator) + the manual physical-device reliability checklist
(`.claude/rules/testing.md`) as the make-or-break gate.

## Build order
Per the approved plan (Part C): scaffold → models+repo → scheduler spine (device gate) →
permissions → Home+Cadence → Editor → Ringing+snooze+stop-all → wake-proof → fade-in/
escalation/sounds → export/import → polish. Stop-and-review at each **Gate**.
