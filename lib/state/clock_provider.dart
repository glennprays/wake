/// Injectable clock for the ringing controller.
///
/// Provides [DateTime.now] (UTC) by default. Override in tests with a fixed
/// [DateTime] to make [RingingSession.startedAt] deterministic.
library;

import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'clock_provider.g.dart';

/// A zero-argument function that returns the current wall-clock time.
typedef WakeClock = DateTime Function();

/// Provides `() => DateTime.now().toUtc()` in production.
@Riverpod(keepAlive: true)
WakeClock clock(Ref ref) => () => DateTime.now().toUtc();
