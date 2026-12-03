/// A controllable timer double for host tests of the ringing controller.
///
/// Allows tests to fire the auto-silence timer immediately without waiting for
/// wall-clock time, and to verify whether a timer was cancelled.
library;

import 'dart:async';

/// Records the most recently scheduled timer and lets the test fire it manually.
///
/// Usage:
/// ```dart
/// final fake = FakeTimerFactory();
/// // Override the provider:
/// timerFactoryProvider.overrideWith((ref) => fake.call)
/// // Fire the pending timer:
/// fake.fire();
/// ```
class FakeTimerFactory {
  _FakeTimer? _pending;

  /// Called by the ringing controller to schedule the auto-silence callback.
  /// Duration of the most recently created timer.
  Duration? lastDuration;

  Timer call(Duration duration, void Function() callback) {
    lastDuration = duration;
    final t = _FakeTimer(duration, callback);
    _pending = t;
    return t;
  }

  /// Fires the most recently scheduled timer (if it's still active).
  void fire() {
    final t = _pending;
    if (t != null && t.isActive) t._fire();
  }

  /// Whether a timer is scheduled and has not been cancelled.
  bool get hasPendingTimer => _pending?.isActive ?? false;

  /// Whether the most recently scheduled timer was subsequently cancelled.
  bool get wasCancelled => _pending != null && !(_pending!.isActive);
}

class _FakeTimer implements Timer {
  _FakeTimer(this.duration, this._callback);

  final Duration duration;
  final void Function() _callback;

  bool _cancelled = false;
  int _tick = 0;

  void _fire() {
    if (!_cancelled) {
      _tick++;
      _callback();
    }
  }

  @override
  void cancel() => _cancelled = true;

  @override
  bool get isActive => !_cancelled;

  @override
  int get tick => _tick;
}
