/// WakeToggle — the shared on/off primitive used by group rows.
///
/// Implements the DESIGN_BRIEF §6 toggle grammar exactly:
///   On  = solid white track (52×30, r16) + dark knob (22×22) on the right
///         + "ARMED" label to the left of the track
///   Off = transparent track + 1.5 px rgba(255,255,255,.16) border
///         + gray knob on the left + "OFF" label
///
/// Respects [MediaQuery.disableAnimations]: when true the knob and track
/// jump instantly (no AnimatedContainer/AnimatedPositioned), so widget tests
/// can settle without looping through animation frames.
library;

import 'package:flutter/material.dart';
import 'package:wake/theme/tokens.dart' as tok;

class WakeToggle extends StatelessWidget {
  const WakeToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.showLabels = true,
  });

  /// Current armed state.
  final bool value;

  /// Called when the user taps the toggle.
  final ValueChanged<bool> onChanged;

  /// Whether to show the ARMED / OFF state label to the left of the track.
  ///
  /// Defaults to true (group-row usage). Pass false in settings rows where
  /// the surrounding context already names the setting.
  final bool showLabels;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.of(context).disableAnimations;

    return GestureDetector(
      onTap: () => onChanged(!value),
      behavior: HitTestBehavior.opaque,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // ── State label (optional) ────────────────────────────────────
          if (showLabels) ...[
            reduced
                ? _StateLabel(value: value)
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 150),
                    child: _StateLabel(key: ValueKey(value), value: value),
                  ),
            const SizedBox(width: 8),
          ],

          // ── Track + knob ──────────────────────────────────────────────
          reduced
              ? _StaticTrack(value: value)
              : _AnimatedTrack(value: value),
        ],
      ),
    );
  }
}

// ─── State label ─────────────────────────────────────────────────────────────

class _StateLabel extends StatelessWidget {
  const _StateLabel({super.key, required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) {
    return Text(
      value ? 'ARMED' : 'OFF',
      style: TextStyle(
        fontFamily: 'GeneralSans',
        fontWeight: FontWeight.w600,
        fontSize: 11,
        letterSpacing: 11 * tok.lsArmedOff,
        color: value ? tok.text : tok.dormant,
        height: 1.0,
      ),
    );
  }
}

// ─── Static (reduced-motion) track ───────────────────────────────────────────

class _StaticTrack extends StatelessWidget {
  const _StaticTrack({required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) {
    final knobLeft =
        value ? tok.toggleWidth - tok.toggleKnobSize - 4.0 : 4.0;

    return Container(
      width: tok.toggleWidth,
      height: tok.toggleHeight,
      decoration: BoxDecoration(
        color: value ? tok.accent : Colors.transparent,
        borderRadius: BorderRadius.circular(tok.radius16),
        border: value
            ? null
            : Border.all(color: tok.border16, width: 1.5),
      ),
      child: Stack(
        children: [
          Positioned(
            top: (tok.toggleHeight - tok.toggleKnobSize) / 2,
            left: knobLeft,
            child: Container(
              width: tok.toggleKnobSize,
              height: tok.toggleKnobSize,
              decoration: BoxDecoration(
                color: value ? tok.bgNight : tok.dormant,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Animated (full-motion) track ────────────────────────────────────────────

class _AnimatedTrack extends StatelessWidget {
  const _AnimatedTrack({required this.value});

  final bool value;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
      width: tok.toggleWidth,
      height: tok.toggleHeight,
      decoration: BoxDecoration(
        color: value ? tok.accent : Colors.transparent,
        borderRadius: BorderRadius.circular(tok.radius16),
        border: value
            ? null
            : Border.all(color: tok.border16, width: 1.5),
      ),
      child: Stack(
        children: [
          AnimatedPositioned(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeInOut,
            top: (tok.toggleHeight - tok.toggleKnobSize) / 2,
            left: value
                ? tok.toggleWidth - tok.toggleKnobSize - 4
                : 4,
            child: Container(
              width: tok.toggleKnobSize,
              height: tok.toggleKnobSize,
              decoration: BoxDecoration(
                color: value ? tok.bgNight : tok.dormant,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
