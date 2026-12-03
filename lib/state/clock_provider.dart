/// The app's single canonical injectable clock.
///
/// [clockProvider] returns a [WakeClock] — a zero-arg function yielding the
/// current wall-clock instant as a local [DateTime] (`DateTime.now()`). It is
/// the **one** clock seam in the app: the ringing controller/screen, the
/// next-alarm computation, and the Home indicators all read it, so a single
/// test override pins time everywhere deterministically.
///
/// ## Contract
/// `clockProvider()` yields a **local** `DateTime` (not UTC). Callers convert as
/// they need:
///   * need UTC?           → `clockProvider()().toUtc()`
///   * need a zoned instant? → `tz.TZDateTime.from(clockProvider()(), location)`
///     with the separate `timezoneLocationProvider`.
/// Keeping zone resolution out of the clock is deliberate — the clock answers
/// "what instant is it", the location provider answers "in which zone".
///
/// Override in tests with a fixed [DateTime] to make time deterministic:
/// ```dart
/// clockProvider.overrideWith((ref) => () => DateTime.utc(2026, 1, 15, 6, 0))
/// ```
library;

import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:timezone/timezone.dart' as tz;

part 'clock_provider.g.dart';

/// A zero-argument function that returns the current wall-clock time.
typedef WakeClock = DateTime Function();

/// Provides `() => DateTime.now()` (local wall clock) in production.
@Riverpod(keepAlive: true)
WakeClock clock(Ref ref) => DateTime.now;

/// Returns a factory for the current timezone [tz.Location].
///
/// Kept separate from the canonical [clockProvider] (clock answers "what
/// instant", this answers "in which zone"). Defaults to `() => tz.local`.
/// Override in tests with a known location:
/// ```dart
/// timezoneLocationProvider.overrideWith((ref) => () => tz.getLocation('UTC'))
/// ```
@riverpod
tz.Location Function() timezoneLocation(Ref ref) =>
    () => tz.local;

/// Ticks every 15 s so time-derived UI (the Home countdown) stays current.
/// Watch it next to [clockProvider]; the value itself is meaningless.
@riverpod
class MinuteTick extends _$MinuteTick {
  @override
  int build() {
    final timer = Timer.periodic(const Duration(seconds: 15), (_) => state++);
    ref.onDispose(timer.cancel);
    return 0;
  }
}
