# ADR 0005 — Riverpod 3 (codegen) for state management

**Status:** Accepted · **Date:** 2026-06-25

## Context
`build-spec.md` §7 says pick one of Riverpod / flutter_bloc and keep the scheduler behind a
repository. This is a portfolio/showcase, so idiom and compile-safety matter.

## Decision
Use **Riverpod 3 with `riverpod_generator` (codegen)**. Controllers for: group list, group
editor, and the ringing session. The `AlarmScheduler` and `AlarmRepository` are exposed as
providers so they can be overridden in tests.

## Consequences
- Compile-time-safe providers, less boilerplate, first-class async — reads well in a showcase.
- Business logic stays in providers/plain functions (testable), not in widgets.
- Codegen step: `dart run build_runner build --delete-conflicting-outputs`.
