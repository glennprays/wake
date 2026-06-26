/// Shake wake-proof challenge — occupies the dismiss-area seam of the Dawn
/// ringing screen when a group is configured with [WakeProofType.shake].
///
/// Subscribes to the device accelerometer via `sensors_plus`. Each sample's
/// vector magnitude √(x²+y²+z²) is fed into [ShakeProgress]. A warm-white
/// progress bar fills as the user shakes; when complete, the alarm is stopped.
/// SNOOZE remains accessible at all times.
///
/// ## Sensor boundary
/// `sensors_plus` is only wired in the UI layer — all logic lives in the pure
/// [ShakeProgress] accumulator. On host machines (test environment) the
/// accelerometer stream may be unavailable; errors are silently swallowed and
/// the **"tap to simulate motion"** affordance is the primary test path.
///
/// ## Simulate tap
/// Each tap injects one above-threshold sample followed by one below-threshold
/// re-arm sample — equivalent to one qualifying shake. After
/// [ShakeProgress.defaultRequiredShakes] taps the challenge completes and
/// [onStop] is called.
library;

import 'dart:async' show StreamSubscription, runZonedGuarded;
import 'dart:math' show sqrt;

import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:wake/services/wake_challenges.dart';
import 'package:wake/state/ringing_controller.dart';
import 'package:wake/theme/tokens.dart' as tok;

// ─── On-dawn text palette (DESIGN_BRIEF §1 "on-dawn text") ───────────────────

const Color _onDawnEyebrow = Color.fromARGB(209, 255, 246, 239); // .82
const Color _onDawnBody = Color.fromARGB(184, 255, 246, 239); // .72
const Color _onDawnHint = Color.fromARGB(128, 255, 246, 239); // .50

/// Progress track — warm-white rgba(255,246,239, 0.16).
/// 0.16 × 255 = 40.8 → 41 = 0x29
const Color _shakeTrack = Color.fromARGB(41, 255, 246, 239);

// ─── ShakeChallengeArea ───────────────────────────────────────────────────────

/// Seam-contract widget that shows the shake progress bar + simulate affordance.
///
/// [onStop] is called when [ShakeProgress.isComplete].
/// [onSnooze] is called when SNOOZE N is tapped.
///
/// [initialProgress] is used only in golden tests (to snapshot a mid-progress
/// state). Production callers omit it; the initial state is zero progress.
class ShakeChallengeArea extends StatefulWidget {
  const ShakeChallengeArea({
    super.key,
    required this.session,
    required this.onStop,
    required this.onSnooze,
    this.initialProgress = const ShakeProgress(),
  });

  final RingingSession session;

  /// Called when the required number of shakes is reached.
  final VoidCallback onStop;

  /// Called when SNOOZE N is tapped.
  final VoidCallback onSnooze;

  /// Starting [ShakeProgress]. Defaults to zero progress.
  final ShakeProgress initialProgress;

  @override
  State<ShakeChallengeArea> createState() => _ShakeChallengeAreaState();
}

class _ShakeChallengeAreaState extends State<ShakeChallengeArea> {
  late ShakeProgress _progress;
  StreamSubscription<AccelerometerEvent>? _sensorSub;

  @override
  void initState() {
    super.initState();
    _progress = widget.initialProgress;
    _subscribeSensor();
  }

  @override
  void dispose() {
    // cancel() returns a Future; ignore the result so MissingPluginException
    // from the event-channel teardown on the test host does not leak.
    _sensorSub?.cancel().ignore();
    super.dispose();
  }

  // ─── Sensor wiring ──────────────────────────────────────────────────────

  /// Subscribes to the accelerometer stream.
  ///
  /// Errors are silently ignored — the simulate-tap affordance remains fully
  /// functional without a physical sensor.
  ///
  /// [runZonedGuarded] protects against the fire-and-forget
  /// `invokeMethod('setAccelerationSamplingPeriod', …)` inside sensors_plus,
  /// which throws `MissingPluginException` as an unhandled zone error on the
  /// test host (this would otherwise surface as a golden-test failure because
  /// `matchesGoldenFile` fully pumps all pending work before comparing).
  void _subscribeSensor() {
    runZonedGuarded(
      () {
        try {
          _sensorSub = accelerometerEventStream(
            samplingPeriod: SensorInterval.gameInterval,
          ).listen(
            _onAccelerometerEvent,
            onError: (_) {/* no sensor — silently ignore stream errors */},
            cancelOnError: false,
          );
        } catch (_) {
          // Stream factory threw synchronously — no sensor available.
        }
      },
      (error, stack) {/* swallow zone errors from sensors_plus on the test host */},
    );
  }

  void _onAccelerometerEvent(AccelerometerEvent event) {
    final magnitude = sqrt(
      event.x * event.x + event.y * event.y + event.z * event.z,
    );
    _advanceProgress(_progress.registerShakeSample(magnitude));
  }

  // ─── Simulate tap ────────────────────────────────────────────────────────

  /// Injects one above-threshold + one below-threshold sample — equivalent to
  /// a single qualifying shake — for testing and demo without a physical device.
  void _simulateShake() {
    final afterHigh = _progress.registerShakeSample(
      ShakeProgress.defaultThreshold + 5,
    );
    final afterLow = afterHigh.registerShakeSample(
      ShakeProgress.defaultThreshold - 5,
    );
    _advanceProgress(afterLow);
  }

  void _advanceProgress(ShakeProgress next) {
    if (next == _progress) return;
    setState(() => _progress = next);
    if (next.isComplete) {
      widget.onStop();
    }
  }

  // ─── Build ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final snoozeMinutes = widget.session.group.snoozeDuration.inMinutes;
    final progressValue = _progress.progress;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // ── Eyebrow ───────────────────────────────────────────────────────
        Text(
          'Shake to stop',
          textAlign: TextAlign.center,
          style: tok.sectionHeader(size: 11, color: _onDawnEyebrow),
        ),
        const SizedBox(height: 14),
        // ── Status copy ───────────────────────────────────────────────────
        if (!_progress.isComplete)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Shake — keep going',
              textAlign: TextAlign.center,
              style: tok.bodyStyle(size: 15, color: _onDawnBody),
            ),
          ),
        // ── Progress bar ──────────────────────────────────────────────────
        _ShakeProgressBar(progress: progressValue),
        const SizedBox(height: 16),
        // ── Simulate-motion affordance ────────────────────────────────────
        GestureDetector(
          key: const Key('shake_simulate'),
          onTap: _simulateShake,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'tap to simulate motion',
              textAlign: TextAlign.center,
              style: tok.captionStyle(color: _onDawnHint),
            ),
          ),
        ),
        const SizedBox(height: 14),
        // ── SNOOZE (always reachable) ─────────────────────────────────────
        SizedBox(
          height: 56,
          child: OutlinedButton(
            onPressed: widget.onSnooze,
            style: OutlinedButton.styleFrom(
              foregroundColor: tok.onDawnWarm,
              side: const BorderSide(color: tok.border16, width: 1.5),
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(tok.radius11)),
              ),
              backgroundColor: Colors.transparent,
              elevation: 0,
              shadowColor: Colors.transparent,
            ),
            child: Text(
              'SNOOZE $snoozeMinutes',
              style: tok.buttonStyle(size: 13, color: tok.onDawnWarm).copyWith(
                letterSpacing: 13 * tok.lsArmedOff,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─── Progress bar ─────────────────────────────────────────────────────────────

/// Warm-white fill on a dim warm-white track.
///
/// Track: full width, 8 px tall, r7, `rgba(255,246,239,0.16)`.
/// Fill: [progress] × full width, same height and radius, `tok.onDawnWarm`.
/// A [TweenAnimationBuilder] + [CustomPaint] drives the smooth 200 ms update
/// without a [LayoutBuilder] — this keeps the widget compatible with
/// [IntrinsicHeight], which the ringing screen uses to let the dismiss-area
/// column scroll when content is taller than the viewport.
class _ShakeProgressBar extends StatelessWidget {
  const _ShakeProgressBar({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 8,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: progress.clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        builder: (context, value, child) => CustomPaint(
          painter: _ProgressBarPainter(
            progress: value,
            trackColor: _shakeTrack,
            fillColor: tok.onDawnWarm,
            radius: tok.radius7,
          ),
        ),
      ),
    );
  }
}

// ─── Progress bar painter ─────────────────────────────────────────────────────

/// Draws the track and animated fill for [_ShakeProgressBar].
///
/// Both track and fill use rounded rectangles with [radius]. The fill width
/// is [progress] × the full canvas width.
class _ProgressBarPainter extends CustomPainter {
  const _ProgressBarPainter({
    required this.progress,
    required this.trackColor,
    required this.fillColor,
    required this.radius,
  });

  final double progress;
  final Color trackColor;
  final Color fillColor;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(radius);
    // Track
    canvas.drawRRect(
      RRect.fromLTRBR(0, 0, size.width, size.height, r),
      Paint()..color = trackColor,
    );
    // Fill
    if (progress > 0) {
      final fillW = (size.width * progress).clamp(0.0, size.width);
      canvas.drawRRect(
        RRect.fromLTRBR(0, 0, fillW, size.height, r),
        Paint()..color = fillColor,
      );
    }
  }

  @override
  bool shouldRepaint(_ProgressBarPainter old) =>
      old.progress != progress ||
      old.trackColor != trackColor ||
      old.fillColor != fillColor ||
      old.radius != radius;
}
