/// Math wake-proof challenge — occupies the dismiss-area seam of the Dawn
/// ringing screen when a group is configured with [WakeProofType.math].
///
/// Shows an arithmetic equation (Clash Display, displayM size) and a 3-column
/// keypad. The user must enter the correct answer to stop the alarm. Wrong
/// answers clear the field and run a brief shake animation. SNOOZE remains
/// accessible at all times (challenges never trap the user).
///
/// ## Test determinism
/// Pass a seeded [Random] via [random] to pin the generated equation in widget
/// and golden tests. Null (default) uses [Random] in production.
///
/// ## Reduced motion
/// The wrong-answer shake runs under all motion settings — it is functional
/// feedback, not decoration.
library;

import 'dart:math' show Random, sin, pi;

import 'package:flutter/material.dart';
import 'package:wake/services/wake_challenges.dart';
import 'package:wake/state/ringing_controller.dart';
import 'package:wake/theme/tokens.dart' as tok;

// ─── On-dawn text palette (DESIGN_BRIEF §1 "on-dawn text") ───────────────────

/// Eyebrow / section-header text — warm-white .82 opacity.
const Color _onDawnEyebrow = Color.fromARGB(209, 255, 246, 239);

/// Key background — warm-white rgba(255,246,239, 0.08).
/// 0.08 × 255 = 20.4 → 20 = 0x14
const Color _keyBg = Color.fromARGB(20, 255, 246, 239);

/// Key border — warm-white rgba(255,246,239, 0.20).
/// 0.20 × 255 = 51 = 0x33
const Color _keyBorder = Color.fromARGB(51, 255, 246, 239);

// ─── MathChallengeArea ────────────────────────────────────────────────────────

/// Seam-contract widget that shows the math equation + keypad dismiss flow.
///
/// [onStop] is called when the user enters the correct answer.
/// [onSnooze] is called when the user taps SNOOZE N.
class MathChallengeArea extends StatefulWidget {
  const MathChallengeArea({
    super.key,
    required this.session,
    required this.onStop,
    required this.onSnooze,
    this.random,
  });

  final RingingSession session;

  /// Called when the correct answer is entered — equivalent to STOP.
  final VoidCallback onStop;

  /// Called when SNOOZE N is tapped.
  final VoidCallback onSnooze;

  /// Injected [Random] instance for test determinism.
  ///
  /// When null (production), a fresh [Random] is used. In tests, pass a
  /// seeded instance to pin the generated equation.
  final Random? random;

  @override
  State<MathChallengeArea> createState() => _MathChallengeAreaState();
}

class _MathChallengeAreaState extends State<MathChallengeArea>
    with SingleTickerProviderStateMixin {
  late final MathChallenge _challenge;
  String _entered = '';
  late final AnimationController _shakeCtrl;

  @override
  void initState() {
    super.initState();
    _challenge = generateMathChallenge(widget.random ?? Random());
    _shakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
  }

  @override
  void dispose() {
    _shakeCtrl.dispose();
    super.dispose();
  }

  // ─── Key tap handler ────────────────────────────────────────────────────

  void _onKey(String key) {
    if (key == '⌫') {
      if (_entered.isNotEmpty) {
        setState(() {
          _entered = _entered.substring(0, _entered.length - 1);
        });
      }
      return;
    }

    final answerLength = _challenge.answer.toString().length;
    if (_entered.length >= answerLength) return; // max digits reached

    final next = _entered + key;

    if (next.length == answerLength) {
      final parsed = int.tryParse(next);
      if (parsed != null && checkMathAnswer(_challenge, parsed)) {
        // Correct — dismiss the alarm.
        widget.onStop();
        return;
      } else {
        // Wrong — clear the field immediately and run the shake animation.
        setState(() => _entered = '');
        _shakeCtrl.forward(from: 0).then((_) {
          if (mounted) _shakeCtrl.reset();
        });
        return;
      }
    }

    setState(() => _entered = next);
  }

  // ─── Build ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final snoozeMinutes = widget.session.group.snoozeDuration.inMinutes;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // ── Eyebrow ───────────────────────────────────────────────────────
        Text(
          'Solve to stop',
          textAlign: TextAlign.center,
          style: tok.sectionHeader(size: 11, color: _onDawnEyebrow),
        ),
        const SizedBox(height: 16),
        // ── Equation ──────────────────────────────────────────────────────
        Text(
          _challenge.prompt,
          textAlign: TextAlign.center,
          style: tok.displayM(color: tok.onDawnWarm),
        ),
        const SizedBox(height: 20),
        // ── Answer field ──────────────────────────────────────────────────
        _AnswerField(entered: _entered, shakeCtrl: _shakeCtrl),
        const SizedBox(height: 20),
        // ── 3-col keypad ──────────────────────────────────────────────────
        _MathKeypad(onKey: _onKey),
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

// ─── Answer field ─────────────────────────────────────────────────────────────

/// Displays the digits entered so far, centred on a warm-white underline.
///
/// Runs a horizontal shake animation (decaying sinusoid) when [shakeCtrl]
/// is active, signalling a wrong answer.
class _AnswerField extends StatelessWidget {
  const _AnswerField({required this.entered, required this.shakeCtrl});

  final String entered;
  final AnimationController shakeCtrl;

  @override
  Widget build(BuildContext context) {
    final display = entered.isEmpty ? '—' : entered;

    final child = Container(
      key: const Key('math_answer_field'),
      height: 56,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: tok.onDawnWarm, width: 1.5),
        ),
      ),
      child: Text(
        display,
        style: tok.displayM(color: tok.onDawnWarm).copyWith(
          fontFeatures: tok.tabularFigures,
        ),
      ),
    );

    return AnimatedBuilder(
      animation: shakeCtrl,
      builder: (_, innerChild) {
        final value = shakeCtrl.value;
        // Decaying sinusoidal oscillation: ±6 px, 4 cycles, amplitude decays.
        final dx = shakeCtrl.isAnimating
            ? 6.0 * sin(value * pi * 8) * (1.0 - value)
            : 0.0;
        return Transform.translate(
          offset: Offset(dx, 0),
          child: innerChild,
        );
      },
      child: child,
    );
  }
}

// ─── Keypad ───────────────────────────────────────────────────────────────────

/// 4 rows × 3 columns numpad.
///
/// Layout: [1][2][3] / [4][5][6] / [7][8][9] / [⌫][0][—empty—]
class _MathKeypad extends StatelessWidget {
  const _MathKeypad({required this.onKey});

  final void Function(String key) onKey;

  static const _rows = [
    ['1', '2', '3'],
    ['4', '5', '6'],
    ['7', '8', '9'],
    ['⌫', '0', null],
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: _rows.map((row) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: row.map<Widget>((key) {
              if (key == null) {
                return const Expanded(child: SizedBox.shrink());
              }
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: _KeyButton(label: key, onTap: () => onKey(key)),
                ),
              );
            }).toList(),
          ),
        );
      }).toList(),
    );
  }
}

/// Single keypad key — h50, r9, warm-white text, `rgba(255,246,239,0.08)` bg,
/// `rgba(255,246,239,0.20)` 1 px border (DESIGN_BRIEF §6).
class _KeyButton extends StatelessWidget {
  const _KeyButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: ValueKey('math_key_$label'),
      onTap: onTap,
      child: Container(
        height: 50,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _keyBg,
          border: Border.all(color: _keyBorder),
          borderRadius: BorderRadius.circular(tok.radius9),
        ),
        child: Text(
          label,
          style: tok.buttonStyle(size: 20, color: tok.onDawnWarm).copyWith(
            letterSpacing: 0,
          ),
        ),
      ),
    );
  }
}
