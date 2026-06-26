---
description: Dart/Flutter style and architecture rules for Wake
paths:
  - "lib/**/*.dart"
  - "test/**/*.dart"
---

# Dart / Flutter conventions (Wake)

- **Format & lint:** `dart format` (2-space indent, 80-col guide). `flutter analyze` must
  be clean before every commit. Lints come from `flutter_lints` (see `analysis_options.yaml`).
- **Null safety:** no `!` bang on values that can legitimately be null; prefer
  `?.`/`??`/pattern matching. Make illegal states unrepresentable in the model.
- **Immutability:** model classes are immutable with `copyWith`; never mutate in place.
- **Feature-first layout** (`build-spec.md` §8):
  `models/ · data/ · services/ · state/ · ui/{home,editor,ringing,onboarding,widgets} · theme/`.
  One responsibility per file; split when a file grows past its job.
- **The scheduler seam is sacred:** nothing outside `services/*_scheduler.dart` imports an
  OS/platform alarm API. App logic talks to the abstract `AlarmScheduler` only.
- **State:** Riverpod 3 with `riverpod_generator` (codegen). Keep providers small;
  business logic in plain testable functions, not inside widgets.
- **Serialization:** `toJson`/`fromJson` round-trip is tested. `Alarm.time` is stored as
  minutes-since-midnight (not a `TimeOfDay`) for stable JSON.
- **IDs:** `osAlarmId` comes from a persisted, overflow-guarded counter and is stable per
  alarm across edits.
- **Strings:** user-facing copy follows the design voice — name by action, sentence case,
  no exclamation marks, no emoji.
- **Tests live beside features** under `test/` mirroring `lib/`. Write the test first for
  pure logic (TDD).
