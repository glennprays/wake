/// EqBars — three-bar equalizer animation for the active sound row.
///
/// Design spec (DESIGN_BRIEF §4):
///   - `scaleY .28 → 1 → .28` (transform origin: bottom).
///   - Duration `.6s`, repeat infinite.
///   - Stagger: bar 0 at 0 s, bar 1 at 0.2 s, bar 2 at 0.4 s.
///   - Reduced-motion: freeze all bars at `scaleY .7`, no animation.
///
/// Usage:
/// ```dart
/// EqBars(isPlaying: _previewingId == soundId)
/// ```
library;

import 'package:flutter/material.dart';
import 'package:wake/theme/tokens.dart' as tok;

/// Three animated bars used as the trailing affordance on a sound row that is
/// currently being previewed.
///
/// Pass `isPlaying: true` to animate; the bars freeze automatically under
/// [MediaQuery.disableAnimations] or when `isPlaying` is false.
class EqBars extends StatefulWidget {
  const EqBars({super.key, required this.isPlaying});

  /// Whether the bars should animate.
  final bool isPlaying;

  @override
  State<EqBars> createState() => _EqBarsState();
}

class _EqBarsState extends State<EqBars> with TickerProviderStateMixin {
  static const int _kBarCount = 3;
  static const double _kMinScale = 0.28;
  static const double _kMaxScale = 1.0;

  /// Frozen height under reduced motion (spec: `scaleY .7`).
  static const double _kFrozenScale = 0.70;

  // Phase offsets as a fraction of the total 600 ms period.
  // Bar 0 starts at 0 ms, bar 1 at 200 ms, bar 2 at 400 ms.
  static const List<double> _kOffsets = [0.0, 200 / 600, 400 / 600];

  late final List<AnimationController> _controllers;
  late final List<Animation<double>> _anims;

  @override
  void initState() {
    super.initState();
    _controllers = List.generate(_kBarCount, (_) {
      return AnimationController(duration: tok.eqDuration, vsync: this);
    });
    _anims = _controllers.map((ctrl) {
      return Tween<double>(begin: _kMinScale, end: _kMaxScale).animate(
        CurvedAnimation(parent: ctrl, curve: Curves.easeInOut),
      );
    }).toList();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(EqBars old) {
    super.didUpdateWidget(old);
    if (old.isPlaying != widget.isPlaying) _sync();
  }

  void _sync() {
    final reduced = MediaQuery.of(context).disableAnimations;
    if (widget.isPlaying && !reduced) {
      for (var i = 0; i < _kBarCount; i++) {
        if (!_controllers[i].isAnimating) {
          _controllers[i].value = _kOffsets[i];
          _controllers[i].repeat(reverse: true);
        }
      }
    } else {
      for (final ctrl in _controllers) {
        ctrl.stop();
      }
    }
  }

  @override
  void dispose() {
    for (final ctrl in _controllers) {
      ctrl.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.of(context).disableAnimations;
    final frozen = !widget.isPlaying || reduced;

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(_kBarCount, (i) {
        return Padding(
          padding: EdgeInsets.only(left: i == 0 ? 0 : 2.0),
          child: frozen
              ? _Bar(scaleY: _kFrozenScale)
              : AnimatedBuilder(
                  animation: _anims[i],
                  builder: (_, _) => _Bar(scaleY: _anims[i].value),
                ),
        );
      }),
    );
  }
}

// ─── Single bar ───────────────────────────────────────────────────────────────

class _Bar extends StatelessWidget {
  const _Bar({required this.scaleY});

  /// Current scale factor (0.0 = invisible, 1.0 = full height).
  final double scaleY;

  static const double _kWidth = 3.0;
  static const double _kMaxHeight = 14.0;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _kWidth,
      height: _kMaxHeight,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: FractionallySizedBox(
          heightFactor: scaleY.clamp(0.0, 1.0),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: tok.text,
              borderRadius: BorderRadius.circular(1.0),
            ),
          ),
        ),
      ),
    );
  }
}
