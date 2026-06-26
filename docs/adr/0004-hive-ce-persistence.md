# ADR 0004 — `hive_ce` for on-device persistence

**Status:** Accepted · **Date:** 2026-06-25

## Context
Wake is fully on-device. Data is small and mostly key-value: alarm groups + their chains +
settings + a persisted `osAlarmId` counter. The original Hive and Isar are effectively
abandoned by their author as of 2026; Isar's Rust core is hard to fork.

## Decision
Use **`hive_ce` (Hive Community Edition, ^2.19.x)** — the maintained Hive fork — for
persistence, behind an `AlarmRepository`. Persistence is the source of truth for boot
re-arm.

## Consequences
- Simple, fast, typed storage that fits the data shape; no SQL overhead.
- If the deferred **wake-stats** feature grows into queryable history, revisit with Drift
  (SQLite) — but that is out of the current milestone.
- The repository hides Hive from the rest of the app, so swapping later is contained.
