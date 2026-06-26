/// Wake-proof challenge logic — the pure, device-free brains behind the math,
/// shake, and scan dismiss challenges.
///
/// ## Deliberate OS/sensor boundary
/// Nothing here imports `sensors_plus`, `mobile_scanner`, or any platform API.
/// The UI (or a device-side adapter) feeds raw data into these pure functions
/// and classes and reacts to their output. This keeps all business rules
/// host-testable without a physical device.
///
/// ## Scan model-gap note
/// `AlarmGroup` currently has no `scanCode` field. `checkScanCode` therefore
/// accepts the expected code as an explicit parameter. The UI layer should pass
/// a per-group stored code once `AlarmGroup.scanCode: String?` is added
/// (requires a model change subject to user approval). Until then the UI can
/// treat "any successful scan" as a pass by always providing a known sentinel or
/// by using a QR code that encodes a value it already knows.
library;

import 'dart:math';

// ─── Math challenge ───────────────────────────────────────────────────────────

/// A single arithmetic prompt together with its expected integer answer.
///
/// `prompt` is a human-readable string such as `"7 × 8 ="` or `"23 + 45 ="`.
/// `answer` is the integer result, always positive.
class MathChallenge {
  const MathChallenge({required this.prompt, required this.answer});

  /// Human-readable equation string, e.g. `"7 × 8 ="`.
  final String prompt;

  /// The correct integer answer; always > 0.
  final int answer;
}

// Private enum — callers only see `MathChallenge`.
enum _MathOp { add, subtract, multiply }

/// Generates a single wake-up-difficulty arithmetic challenge.
///
/// Difficulty contract:
/// - **Addition:** both operands in [10, 99]; sum always positive.
/// - **Subtraction:** left operand in [15, 99], right operand in [2, a–2] so
///   the result is always ≥ 2 and always positive.
/// - **Multiplication:** both operands in [2, 12]; product ≤ 144, no trivial
///   ×0 or ×1.
///
/// Inject [rng] (a [Random] instance) so tests can pin the seed for
/// deterministic output.
MathChallenge generateMathChallenge(Random rng) {
  final op = _MathOp.values[rng.nextInt(_MathOp.values.length)];

  return switch (op) {
    _MathOp.add => _makeAdd(rng),
    _MathOp.subtract => _makeSub(rng),
    _MathOp.multiply => _makeMul(rng),
  };
}

MathChallenge _makeAdd(Random rng) {
  final a = 10 + rng.nextInt(90); // [10, 99]
  final b = 10 + rng.nextInt(90); // [10, 99]
  return MathChallenge(prompt: '$a + $b =', answer: a + b);
}

MathChallenge _makeSub(Random rng) {
  final a = 15 + rng.nextInt(85); // [15, 99]
  // b in [2, a–2] → result in [2, a–2]; a–3 ≥ 12 since a ≥ 15, so nextInt safe.
  final b = 2 + rng.nextInt(a - 3); // [2, a–2]
  return MathChallenge(prompt: '$a - $b =', answer: a - b);
}

MathChallenge _makeMul(Random rng) {
  final a = 2 + rng.nextInt(11); // [2, 12]
  final b = 2 + rng.nextInt(11); // [2, 12]
  return MathChallenge(prompt: '$a × $b =', answer: a * b);
}

/// Returns true if [input] is the correct answer for [challenge].
bool checkMathAnswer(MathChallenge challenge, int input) =>
    input == challenge.answer;

// ─── Shake challenge ──────────────────────────────────────────────────────────

/// Immutable accumulator that tracks progress toward a "shake complete"
/// dismissal.
///
/// Feed accelerometer magnitude samples (m/s², including gravity) into
/// [registerShakeSample]; each call returns a new [ShakeProgress] value.
///
/// ## Debounce
/// A qualifying sample (≥ [threshold]) is counted only when the accumulator is
/// _armed_ — i.e., the previous sample was below [threshold]. After a shake is
/// counted the accumulator is _disarmed_; it re-arms only once the magnitude
/// drops below [threshold] again. This prevents a single sustained spike from
/// completing the challenge.
///
/// ## OS/sensor boundary
/// The `sensors_plus` accelerometer stream and the math to convert raw X/Y/Z
/// readings into a scalar magnitude belong in the UI / device adapter layer —
/// not here.
class ShakeProgress {
  /// Magnitude threshold in m/s² (total accelerometer vector including gravity).
  ///
  /// Device at rest ≈ 9.8 m/s² (gravity). A deliberate shake easily exceeds
  /// 15 m/s². Default of 15.0 m/s² requires a firm but achievable motion.
  static const double defaultThreshold = 15.0;

  /// Number of qualifying shakes required to reach [progress] == 1.0.
  static const int defaultRequiredShakes = 10;

  /// Creates a fresh (zero-progress) shake accumulator.
  const ShakeProgress({
    this.requiredShakes = defaultRequiredShakes,
    this.threshold = defaultThreshold,
  })  : _count = 0,
        _armed = true;

  // Private named constructor used internally for immutable transitions.
  // ignore: prefer_initializing_formals — Dart allows `this._field` formals
  // for private fields; we use them explicitly to keep names readable.
  const ShakeProgress._({
    required this.requiredShakes,
    required this.threshold,
    required this._count,
    required this._armed,
  });

  /// Number of qualifying shakes required to complete the challenge.
  final int requiredShakes;

  /// Magnitude threshold for a qualifying shake (m/s²).
  final double threshold;

  final int _count;
  final bool _armed; // true ↔ ready to count the next qualifying sample

  /// Completion fraction in [0.0, 1.0].
  double get progress =>
      _count >= requiredShakes ? 1.0 : _count / requiredShakes;

  /// True once the required number of qualifying shakes has been reached.
  bool get isComplete => _count >= requiredShakes;

  /// Returns the next state after feeding a magnitude sample.
  ///
  /// [magnitude] — total accelerometer vector magnitude in m/s².
  ///
  /// - If [isComplete], the same instance is returned (no further changes).
  /// - If [magnitude] ≥ [threshold] and the accumulator is armed, the shake
  ///   count increments and the accumulator becomes disarmed.
  /// - If [magnitude] < [threshold] and the accumulator is disarmed, it
  ///   re-arms (ready for the next shake).
  /// - Otherwise the same instance is returned unchanged.
  ShakeProgress registerShakeSample(double magnitude) {
    if (isComplete) return this;

    if (magnitude >= threshold) {
      if (_armed) {
        return ShakeProgress._(
          requiredShakes: requiredShakes,
          threshold: threshold,
          count: _count + 1,
          armed: false,
        );
      }
      // Still above threshold and disarmed — ignore.
      return this;
    } else {
      // Below threshold — re-arm if currently disarmed.
      if (!_armed) {
        return ShakeProgress._(
          requiredShakes: requiredShakes,
          threshold: threshold,
          count: _count,
          armed: true,
        );
      }
      // Already armed and below threshold — no state change.
      return this;
    }
  }

  @override
  String toString() =>
      'ShakeProgress(count: $_count/$requiredShakes, '
      'progress: ${(progress * 100).toStringAsFixed(0)}%, '
      'armed: $_armed)';
}

// ─── Scan challenge ───────────────────────────────────────────────────────────

/// Returns true if [scanned] exactly matches [expected] (case-sensitive).
///
/// The caller is responsible for supplying the expected code from the group
/// configuration. See the scan model-gap note at the top of this file for
/// guidance on how to wire this once `AlarmGroup.scanCode` is added.
bool checkScanCode(String expected, String scanned) => scanned == expected;
