/// Injectable timer factory for the ringing controller.
///
/// Provides [Timer.new] by default. Override in tests with [FakeTimerFactory]
/// (see `test/support/fake_timer_factory.dart`) to drive the auto-silence
/// timer without waiting for wall-clock time.
library;

import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'timer_factory_provider.g.dart';

/// A function that creates a [Timer] — identical signature to [Timer.new].
///
/// Injected into [RingingController] so the auto-silence deadline is
/// controllable in host tests without needing [fakeAsync].
typedef WakeTimerFactory = Timer Function(
  Duration duration,
  void Function() callback,
);

/// Provides [Timer.new] in production; override with a fake in tests.
@Riverpod(keepAlive: true)
WakeTimerFactory timerFactory(Ref ref) => Timer.new;
