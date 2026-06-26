/// Tests for wake-proof challenge logic.
///
/// Math: generation, arithmetic correctness, difficulty bounds, check function,
/// seeded-RNG determinism.
/// Shake: accumulation, sub-threshold rejection, debounce, completion.
/// Scan: exact-match check.
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:wake/services/wake_challenges.dart';

// ─── helpers ─────────────────────────────────────────────────────────────────

/// Parses a prompt of the form "a op b =" and returns [a, op, b].
(int a, String op, int b) _parsePrompt(String prompt) {
  // prompt format: "23 + 45 =" or "7 × 8 =" or "50 - 17 ="
  final parts = prompt.trimRight().split(' ');
  // parts: ['23', '+', '45', '=']
  assert(parts.length == 4 && parts[3] == '=',
      'Unexpected prompt format: "$prompt"');
  return (int.parse(parts[0]), parts[1], int.parse(parts[2]));
}

/// Computes expected answer from parsed prompt parts.
int _computeExpected(int a, String op, int b) => switch (op) {
      '+' => a + b,
      '-' => a - b,
      '×' => a * b,
      _ => throw StateError('Unknown operator "$op" in prompt'),
    };

// ─── Math ─────────────────────────────────────────────────────────────────────

void main() {
  group('generateMathChallenge', () {
    test('seeded RNG produces deterministic challenge', () {
      final c1 = generateMathChallenge(Random(42));
      final c2 = generateMathChallenge(Random(42));

      expect(c1.prompt, c2.prompt);
      expect(c1.answer, c2.answer);
    });

    test('different seeds produce different challenges (almost always)', () {
      final c1 = generateMathChallenge(Random(1));
      final c2 = generateMathChallenge(Random(99999));

      // Astronomically unlikely to collide — if this becomes flaky, pick
      // other seeds.
      expect(c1.prompt == c2.prompt && c1.answer == c2.answer, isFalse);
    });

    test('generated answer always matches the prompt arithmetic', () {
      for (var seed = 0; seed < 200; seed++) {
        final challenge = generateMathChallenge(Random(seed));
        final (a, op, b) = _parsePrompt(challenge.prompt);
        final expected = _computeExpected(a, op, b);
        expect(
          challenge.answer,
          expected,
          reason: 'Seed $seed: prompt "${challenge.prompt}" → '
              'expected $expected, got ${challenge.answer}',
        );
      }
    });

    test('multiply operands are never 0 or 1 (no trivial ×0/×1)', () {
      var sawMultiply = false;
      for (var seed = 0; seed < 500; seed++) {
        final challenge = generateMathChallenge(Random(seed));
        final (a, op, b) = _parsePrompt(challenge.prompt);
        if (op == '×') {
          sawMultiply = true;
          expect(a, greaterThanOrEqualTo(2),
              reason: 'Seed $seed: multiply left operand < 2');
          expect(b, greaterThanOrEqualTo(2),
              reason: 'Seed $seed: multiply right operand < 2');
        }
      }
      // We should encounter multiplication in 500 attempts.
      expect(sawMultiply, isTrue, reason: 'No multiply challenge generated');
    });

    test('add operands are two-digit (10–99) and answer is positive', () {
      var sawAdd = false;
      for (var seed = 0; seed < 500; seed++) {
        final challenge = generateMathChallenge(Random(seed));
        final (a, op, b) = _parsePrompt(challenge.prompt);
        if (op == '+') {
          sawAdd = true;
          expect(a, inInclusiveRange(10, 99),
              reason: 'Seed $seed: add left operand out of range');
          expect(b, inInclusiveRange(10, 99),
              reason: 'Seed $seed: add right operand out of range');
          expect(challenge.answer, greaterThan(0));
        }
      }
      expect(sawAdd, isTrue, reason: 'No addition challenge generated');
    });

    test('subtract answer is always positive and operands are non-trivial', () {
      var sawSub = false;
      for (var seed = 0; seed < 500; seed++) {
        final challenge = generateMathChallenge(Random(seed));
        final (a, op, b) = _parsePrompt(challenge.prompt);
        if (op == '-') {
          sawSub = true;
          expect(challenge.answer, greaterThan(0),
              reason: 'Seed $seed: subtract answer ≤ 0');
          expect(b, greaterThanOrEqualTo(2),
              reason: 'Seed $seed: subtract right operand < 2');
          expect(a, greaterThan(b),
              reason: 'Seed $seed: a <= b');
        }
      }
      expect(sawSub, isTrue, reason: 'No subtract challenge generated');
    });

    test('multiply product stays within sane range (≤ 144)', () {
      for (var seed = 0; seed < 500; seed++) {
        final challenge = generateMathChallenge(Random(seed));
        final (_, op, _) = _parsePrompt(challenge.prompt);
        if (op == '×') {
          expect(challenge.answer, lessThanOrEqualTo(144),
              reason: 'Seed $seed: multiply product > 144');
        }
      }
    });
  });

  group('checkMathAnswer', () {
    test('returns true when input equals the challenge answer', () {
      final challenge = generateMathChallenge(Random(7));
      expect(checkMathAnswer(challenge, challenge.answer), isTrue);
    });

    test('returns false for a wrong answer', () {
      final challenge = generateMathChallenge(Random(7));
      expect(checkMathAnswer(challenge, challenge.answer + 1), isFalse);
    });

    test('returns false for zero when zero is not the answer', () {
      // Arithmetic ensures answer > 0, so 0 is always wrong.
      final challenge = generateMathChallenge(Random(7));
      if (challenge.answer != 0) {
        expect(checkMathAnswer(challenge, 0), isFalse);
      }
    });

    test('consistent with seeded generation', () {
      final c = generateMathChallenge(Random(123));
      final (a, op, b) = _parsePrompt(c.prompt);
      final correct = _computeExpected(a, op, b);
      expect(checkMathAnswer(c, correct), isTrue);
      expect(checkMathAnswer(c, correct + 5), isFalse);
    });
  });

  // ─── Shake ──────────────────────────────────────────────────────────────────

  group('ShakeProgress', () {
    const threshold = ShakeProgress.defaultThreshold;
    const required = ShakeProgress.defaultRequiredShakes;

    test('starts at zero progress, not complete', () {
      const sp = ShakeProgress();
      expect(sp.progress, 0.0);
      expect(sp.isComplete, isFalse);
    });

    test('sub-threshold samples never advance progress', () {
      var sp = const ShakeProgress();
      for (var i = 0; i < 100; i++) {
        sp = sp.registerShakeSample(threshold - 0.1);
      }
      expect(sp.progress, 0.0);
      expect(sp.isComplete, isFalse);
    });

    test('exactly N qualifying shakes (with drops between) reach 1.0', () {
      var sp = const ShakeProgress();
      for (var i = 0; i < required; i++) {
        sp = sp.registerShakeSample(threshold + 1); // above threshold → counts
        sp = sp.registerShakeSample(threshold - 1); // below threshold → re-arm
      }
      expect(sp.progress, 1.0);
      expect(sp.isComplete, isTrue);
    });

    test('progress increments proportionally (0.1 per shake for default 10)', () {
      var sp = const ShakeProgress();
      sp = sp.registerShakeSample(threshold + 5); // +1 count
      sp = sp.registerShakeSample(threshold - 1); // re-arm
      expect(sp.progress, closeTo(1 / required, 1e-9));
    });

    test(
        'debounce: single sustained spike above threshold counts only once, '
        'even with many repeated high-magnitude samples', () {
      var sp = const ShakeProgress();
      // Flood with many above-threshold samples without dropping below.
      for (var i = 0; i < 50; i++) {
        sp = sp.registerShakeSample(threshold + 10);
      }
      // Only one shake should have been counted.
      expect(sp.progress, closeTo(1 / required, 1e-9));
      expect(sp.isComplete, isFalse);
    });

    test('stays at 1.0 after completion — extra samples have no effect', () {
      var sp = const ShakeProgress();
      for (var i = 0; i < required; i++) {
        sp = sp.registerShakeSample(threshold + 1);
        sp = sp.registerShakeSample(threshold - 1);
      }
      // Already complete — pump more.
      sp = sp.registerShakeSample(threshold + 1);
      sp = sp.registerShakeSample(threshold - 1);
      expect(sp.progress, 1.0);
    });

    test('custom requiredShakes and threshold are respected', () {
      var sp = const ShakeProgress(requiredShakes: 3, threshold: 20.0);
      sp = sp.registerShakeSample(19.9); // below custom threshold
      expect(sp.progress, 0.0);

      sp = sp.registerShakeSample(20.1); // at/above custom threshold
      sp = sp.registerShakeSample(10.0); // re-arm
      sp = sp.registerShakeSample(20.1);
      sp = sp.registerShakeSample(10.0); // re-arm
      sp = sp.registerShakeSample(20.1);
      sp = sp.registerShakeSample(10.0); // re-arm

      expect(sp.isComplete, isTrue);
    });

    test('magnitude exactly at threshold counts as a shake', () {
      var sp = const ShakeProgress();
      sp = sp.registerShakeSample(threshold); // exactly at threshold → counts
      sp = sp.registerShakeSample(threshold - 0.01); // re-arm
      expect(sp.progress, closeTo(1 / required, 1e-9));
    });

    test('isComplete is false at N-1 shakes, true at N', () {
      var sp = const ShakeProgress();
      for (var i = 0; i < required - 1; i++) {
        sp = sp.registerShakeSample(threshold + 1);
        sp = sp.registerShakeSample(threshold - 1);
      }
      expect(sp.isComplete, isFalse);
      sp = sp.registerShakeSample(threshold + 1);
      expect(sp.isComplete, isTrue);
    });
  });

  // ─── Scan ───────────────────────────────────────────────────────────────────

  group('checkScanCode', () {
    test('exact match returns true', () {
      expect(checkScanCode('ABC-123', 'ABC-123'), isTrue);
    });

    test('different code returns false', () {
      expect(checkScanCode('ABC-123', 'XYZ-999'), isFalse);
    });

    test('case-sensitive — uppercase != lowercase', () {
      expect(checkScanCode('abc', 'ABC'), isFalse);
    });

    test('trailing whitespace breaks match', () {
      expect(checkScanCode('CODE', 'CODE '), isFalse);
    });

    test('empty expected matches empty scanned', () {
      expect(checkScanCode('', ''), isTrue);
    });

    test('empty expected does not match non-empty scanned', () {
      expect(checkScanCode('', 'something'), isFalse);
    });
  });
}
