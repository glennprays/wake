/// CadenceLadder — the visual centrepiece of the Home screen.
///
/// Renders the alarm chain of the next armed group with brightness-as-hierarchy:
///
///   Level 0 — hero / imminent (index 0)
///     Clash Display 700, 76 px, accent white, **breathing** (opacity 1→.7→1,
///     3.2 s, easeInOut, ∞). Accompanied by a 9 px dot that breathes in sync.
///
///   Level 1 — second in chain (index 1)
///     Clash Display 600, 30 px, label (#9A9A9C), static.
///
///   Level 2 — third in chain (index 2)
///     Clash Display 600, 26 px, dormant (#6B6B6E), static.
///
///   Level 3 — fourth in chain (index 3)
///     Clash Display 600, 23 px, dormant at .6 opacity, static.
///
///   Overflow — if |alarms| > 4
///     "⋯ +N more" in captionStyle, dormant.
///
/// Breathing respects [MediaQuery.disableAnimations]: when true the hero is
/// static at full opacity (layout unchanged).
///
/// [alarms] must be sorted so that `alarms[0]` is the imminent / next-to-fire
/// alarm. The caller (home screen) handles ordering.
library;

import 'package:flutter/material.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/theme/tokens.dart' as tok;

class CadenceLadder extends StatefulWidget {
  const CadenceLadder({
    super.key,
    required this.alarms,
  });

  /// Chain alarms in display order, `alarms[0]` = next / imminent.
  final List<Alarm> alarms;

  @override
  State<CadenceLadder> createState() => _CadenceLadderState();
}

class _CadenceLadderState extends State<CadenceLadder>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _opacityAnim;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: tok.breatheDuration,
    );
    _opacityAnim = Tween<double>(begin: 1.0, end: 0.7).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
    // Breathing starts only after the first frame so we can read
    // MediaQuery.disableAnimations.
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(CadenceLadder old) {
    super.didUpdateWidget(old);
    _syncAnimation();
  }

  void _syncAnimation() {
    final reducedMotion = MediaQuery.of(context).disableAnimations;
    if (reducedMotion || widget.alarms.isEmpty) {
      // Guard: only stop/reset if actually needed to avoid feedback loops.
      if (_controller.isAnimating) _controller.stop();
      // Reset value only once to avoid triggering notifications repeatedly.
      if (_controller.value != 0.0) _controller.value = 0.0;
    } else {
      if (!_controller.isAnimating) {
        _controller.repeat(reverse: true);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.alarms.isEmpty) return const SizedBox.shrink();

    final displayCount = widget.alarms.length.clamp(0, 4);
    final overflowCount = widget.alarms.length - displayCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Hero row (index 0) ──────────────────────────────────────────
        _HeroRow(opacityAnim: _opacityAnim, alarm: widget.alarms[0]),

        // ── Queued rows (indices 1–3) ───────────────────────────────────
        for (var i = 1; i < displayCount; i++)
          _QueuedRow(alarm: widget.alarms[i], levelIndex: i),

        // ── Overflow indicator ──────────────────────────────────────────
        if (overflowCount > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '⋯ +$overflowCount more',
              style: tok.captionStyle(color: tok.dormant),
            ),
          ),
      ],
    );
  }
}

// ─── Hero row ─────────────────────────────────────────────────────────────────

class _HeroRow extends StatelessWidget {
  const _HeroRow({required this.opacityAnim, required this.alarm});

  final Animation<double> opacityAnim;
  final Alarm alarm;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: opacityAnim,
      builder: (context, _) {
        return Opacity(
          opacity: opacityAnim.value,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _formatTime(alarm),
                style: tok.displayL(color: tok.accent),
              ),
              const SizedBox(width: 10),
              // 9 px breathing dot
              Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(
                  color: tok.accent,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ─── Queued row ───────────────────────────────────────────────────────────────

class _QueuedRow extends StatelessWidget {
  const _QueuedRow({required this.alarm, required this.levelIndex});

  final Alarm alarm;

  /// 1 = second in chain, 2 = third, 3 = fourth (capped at 3).
  final int levelIndex;

  @override
  Widget build(BuildContext context) {
    final style = _styleForLevel(levelIndex);
    final opacity = levelIndex >= 3 ? 0.6 : 1.0;

    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Opacity(
        opacity: opacity,
        child: Text(
          _formatTime(alarm),
          style: style,
        ),
      ),
    );
  }

  TextStyle _styleForLevel(int level) {
    return switch (level) {
      1 => tok.ladderStep(30, color: tok.label),
      2 => tok.ladderStep(26, color: tok.dormant),
      _ => tok.ladderStep(23, color: tok.dormant),
    };
  }
}

// ─── Helpers ──────────────────────────────────────────────────────────────────

String _formatTime(Alarm alarm) {
  final h = alarm.hour.toString().padLeft(2, '0');
  final m = alarm.minute.toString().padLeft(2, '0');
  return '$h:$m';
}
