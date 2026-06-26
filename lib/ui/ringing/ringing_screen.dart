/// Dawn / Ringing screen — the only screen in Wake with color.
///
/// This screen is the exception to the grayscale-at-rest rule. It blooms the
/// warm dawn radial gradient [tok.dawnGradient] and uses on-dawn text colors at
/// graded opacities (DESIGN_BRIEF §1, §5).
///
/// ## Lifecycle
/// Reads [ringingControllerProvider] and auto-dismisses (Navigator.maybePop)
/// when the session becomes null, snoozed, or missed.
///
/// ## Entry point
/// Call [RingingScreen.show] from the platform alarm-trigger wiring. A static
/// [presentDebug] helper is provided for development/test use until native
/// wiring lands.
///
/// ## Challenge seam
/// The dismiss-action area is isolated in [_buildDismissArea]. When wake-proof
/// challenges land (next task), switch on [AlarmGroup.dismissMode] /
/// [AlarmGroup.wakeProofType] there and return the challenge widget. The seam
/// contract is documented in [TapDismissArea].
///
/// ## Reduced motion
/// Sunrise gradient stays fully visible but static — color is content, not
/// decoration, and MUST NOT be hidden. The breathing animation stops entirely.
/// Both behaviours honour [MediaQueryData.disableAnimations].
library;

import 'dart:async';
import 'dart:math' show Random;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/state/clock_provider.dart';
import 'package:wake/state/ringing_controller.dart';
import 'package:wake/theme/tokens.dart' as tok;
import 'package:wake/ui/ringing/challenges/math_challenge_area.dart';
import 'package:wake/ui/ringing/challenges/scan_challenge_area.dart';
import 'package:wake/ui/ringing/challenges/shake_challenge_area.dart';
import 'package:wake/ui/ringing/tap_dismiss_area.dart';

// ─── On-dawn text palette (DESIGN_BRIEF §1 "on-dawn text") ───────────────────

// Warm-white #FFF6EF at graded opacity. Defined as constants to avoid
// deprecated Color.withOpacity and to make the hierarchy legible at a glance.

/// Eyebrow text — .82 opacity.
const Color _onDawnEyebrow = Color.fromARGB(209, 255, 246, 239);

/// Body copy — .72 opacity.
const Color _onDawnBody = Color.fromARGB(184, 255, 246, 239);

/// Hints / secondary captions — .50 opacity.
const Color _onDawnHint = Color.fromARGB(128, 255, 246, 239);

// ─── RingingScreen ────────────────────────────────────────────────────────────

class RingingScreen extends ConsumerStatefulWidget {
  const RingingScreen({
    super.key,
    this.mathChallengeRandom,
  });

  /// Pushes [RingingScreen] as a full-screen route.
  ///
  /// Call this from the platform alarm-fire wiring once native triggering
  /// is implemented. In the meantime [presentDebug] provides a quick entry
  /// for development and widget tests.
  static Future<void> show(BuildContext context) {
    return Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => const RingingScreen(),
      ),
    );
  }

  /// Seeded [Random] injected into [MathChallengeArea] for test/golden
  /// determinism. Null in production — uses [Random()] in the challenge widget.
  final Random? mathChallengeRandom;

  @override
  ConsumerState<RingingScreen> createState() => _RingingScreenState();
}

class _RingingScreenState extends ConsumerState<RingingScreen>
    with TickerProviderStateMixin {
  // ── Animation controllers ────────────────────────────────────────────────
  late final AnimationController _sunriseCtrl;
  late final AnimationController _breatheCtrl;

  // ── Dismissal guard ──────────────────────────────────────────────────────
  bool _dismissScheduled = false;

  // ── Status clock ─────────────────────────────────────────────────────────
  late DateTime _statusTime;
  StreamSubscription<DateTime>? _clockSub;

  @override
  void initState() {
    super.initState();

    // Read the injected clock so tests can pin the displayed status time.
    // The canonical clock is local; this screen still shows UTC (the live
    // periodic tick below also uses UTC). Converting the status clock to local
    // is the next reliability follow-up — keep them consistent for now.
    _statusTime = ref.read(clockProvider)().toUtc();

    _sunriseCtrl = AnimationController(
      duration: tok.sunriseDuration,
      vsync: this,
    );

    _breatheCtrl = AnimationController(
      duration: tok.breatheDurationRing,
      vsync: this,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Start animations once, after the MediaQuery is available.
    // Guard prevents re-start on subsequent dependency changes.
    if (!_sunriseCtrl.isAnimating && _sunriseCtrl.value == 0.0) {
      final reducedMotion = MediaQuery.disableAnimationsOf(context);
      if (!reducedMotion) {
        _sunriseCtrl.forward();
        _breatheCtrl.repeat(reverse: true);
        // Live status clock — updates every second in production.
        _clockSub = Stream.periodic(const Duration(seconds: 1))
            .map((_) => DateTime.now().toUtc())
            .listen((t) {
          if (mounted) setState(() => _statusTime = t);
        });
      } else {
        // Reduced motion: sunrise fully visible and static.
        _sunriseCtrl.value = 1.0;
        // breathe stays at 0.0 (opacity = 1.0 in the Tween below).
      }
    }
  }

  @override
  void dispose() {
    _clockSub?.cancel();
    _sunriseCtrl.dispose();
    _breatheCtrl.dispose();
    super.dispose();
  }

  // ─── Dismiss helpers ────────────────────────────────────────────────────

  void _scheduleDismiss() {
    if (_dismissScheduled || !mounted) return;
    _dismissScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  // ─── Action callbacks (forwarded to the controller) ─────────────────────

  void _handleStop() {
    // ignore: discarded_futures — fire-and-forget; listen() below handles pop.
    ref.read(ringingControllerProvider.notifier).stop();
  }

  void _handleSnooze() {
    // ignore: discarded_futures — fire-and-forget; listen() below handles pop.
    ref.read(ringingControllerProvider.notifier).snooze();
  }

  void _handleStopAll() {
    // ignore: discarded_futures
    ref.read(ringingControllerProvider.notifier).stopAllRemaining();
  }

  // ─── Challenge seam ─────────────────────────────────────────────────────
  //
  // Switches on [AlarmGroup.dismissMode] / [AlarmGroup.wakeProofType] and
  // returns the appropriate dismiss-area widget.
  //
  // Every challenge widget honours the seam contract documented in
  // [TapDismissArea]: calls [onStop] to dismiss, [onSnooze] for snooze, and
  // never hides the "stop all remaining" row (rendered by the caller).
  Widget _buildDismissArea(RingingSession session) {
    final group = session.group;

    if (group.dismissMode == DismissMode.wakeProof) {
      return switch (group.wakeProofType) {
        WakeProofType.math => MathChallengeArea(
            session: session,
            onStop: _handleStop,
            onSnooze: _handleSnooze,
            random: widget.mathChallengeRandom,
          ),
        WakeProofType.shake => ShakeChallengeArea(
            session: session,
            onStop: _handleStop,
            onSnooze: _handleSnooze,
          ),
        WakeProofType.qr => ScanChallengeArea(
            session: session,
            onStop: _handleStop,
            onSnooze: _handleSnooze,
          ),
        null => TapDismissArea(
            session: session,
            onStop: _handleStop,
            onSnooze: _handleSnooze,
          ),
      };
    }

    return TapDismissArea(
      session: session,
      onStop: _handleStop,
      onSnooze: _handleSnooze,
    );
  }

  // ─── Build ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(ringingControllerProvider);

    // Auto-dismiss on terminal states.
    ref.listen<RingingSession?>(ringingControllerProvider, (prev, next) {
      if (next == null || next.snoozed || next.missed) {
        _scheduleDismiss();
      }
    });

    final reducedMotion = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      // The Scaffold background peeks through at the top during the sunrise
      // rise animation (9% translateY offset), providing the dark-to-light
      // reveal effect described in DESIGN_BRIEF §4.
      backgroundColor: tok.bgNight,
      body: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.hardEdge,
        children: [
          // ── Sunrise gradient ─────────────────────────────────────────────
          _SunriseBackground(
            controller: _sunriseCtrl,
            reducedMotion: reducedMotion,
          ),
          // ── Content ──────────────────────────────────────────────────────
          SafeArea(
            child: session == null
                ? const SizedBox.shrink()
                : _RingingContent(
                    session: session,
                    statusTime: _statusTime,
                    breatheCtrl: reducedMotion ? null : _breatheCtrl,
                    dismissArea: _buildDismissArea(session),
                    onStopAll: _handleStopAll,
                  ),
          ),
        ],
      ),
    );
  }
}

// ─── Sunrise gradient background ─────────────────────────────────────────────

/// Full-bleed dawn gradient that rises on entry.
///
/// The container is sized 9% taller than the layout constraint so the bottom
/// edge is below the screen when the translation starts at +9%. As the
/// animation progresses to 0, the gradient fills the viewport exactly.
/// Overflow is clipped by the parent Stack.
///
/// Under reduced motion [reducedMotion] = true, the gradient is rendered fully
/// visible and static. Color is content, not decoration — do NOT hide it.
class _SunriseBackground extends StatelessWidget {
  const _SunriseBackground({
    required this.controller,
    required this.reducedMotion,
  });

  final AnimationController controller;
  final bool reducedMotion;

  @override
  Widget build(BuildContext context) {
    if (reducedMotion) {
      return const DecoratedBox(
        decoration: BoxDecoration(gradient: tok.dawnGradient),
        child: SizedBox.expand(),
      );
    }

    return LayoutBuilder(
      builder: (ctx, constraints) {
        final h = constraints.maxHeight;
        return AnimatedBuilder(
          animation: controller,
          child: SizedBox(
            height: h * 1.09,
            width: constraints.maxWidth,
            child: const DecoratedBox(
              decoration: BoxDecoration(gradient: tok.dawnGradient),
              child: SizedBox.expand(),
            ),
          ),
          builder: (_, child) {
            final progress = CurvedAnimation(
              parent: controller,
              curve: Curves.easeOut,
            ).value;
            final dy = h * 0.09 * (1.0 - progress);
            return Transform.translate(
              offset: Offset(0, dy),
              child: child,
            );
          },
        );
      },
    );
  }
}

// ─── Ringing content ─────────────────────────────────────────────────────────

class _RingingContent extends StatelessWidget {
  const _RingingContent({
    required this.session,
    required this.statusTime,
    required this.breatheCtrl,
    required this.dismissArea,
    required this.onStopAll,
  });

  final RingingSession session;
  final DateTime statusTime;

  /// Null when reduced-motion is active — breathing shows at full opacity.
  final AnimationController? breatheCtrl;

  /// The challenge seam widget (TapDismissArea or future challenge).
  final Widget dismissArea;

  final VoidCallback onStopAll;

  @override
  Widget build(BuildContext context) {
    final group = session.group;
    final alarm = session.alarm;
    final pos = session.position;

    // "remaining" = this alarm + all subsequent ones.
    final remaining = pos.total - pos.index1Based + 1;

    // LayoutBuilder + SingleChildScrollView + ConstrainedBox(minHeight) +
    // IntrinsicHeight keeps Spacers functional when the viewport is taller than
    // the content (they distribute remaining space), while allowing the column
    // to grow beyond the viewport when a challenge widget is tall — the scroll
    // view picks up the overflow without an assertion error.
    //
    // Flow:
    //   1. ConstrainedBox(minH=viewport) → IntrinsicHeight sees minH=viewport
    //   2. IntrinsicHeight measures Column's min-intrinsic height (non-Spacer
    //      children only, since Spacers have intrinsic height = 0).
    //   3. It then tightens to max(viewport, intrinsicHeight).
    //   4. Column fills that tight height; Spacers share any leftover space.
    //   5. SingleChildScrollView handles any excess over the viewport.
    return LayoutBuilder(
      builder: (ctx, constraints) {
        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 12),
                    // ── Status clock ──────────────────────────────────────
                    Text(
                      _fmtTime(statusTime.hour, statusTime.minute),
                      textAlign: TextAlign.center,
                      style: tok.titleStyle(size: 13, color: _onDawnEyebrow),
                    ),
                    const Spacer(flex: 2),
                    // ── Group name eyebrow ────────────────────────────────
                    Text(
                      group.name.toUpperCase(),
                      textAlign: TextAlign.center,
                      style: tok.sectionHeader(
                        size: 11,
                        color: _onDawnEyebrow,
                      ).copyWith(letterSpacing: 11 * tok.lsWeekdayWake),
                    ),
                    const SizedBox(height: 6),
                    // ── Breathing firing time ─────────────────────────────
                    _BreathingTime(
                      hour: alarm.hour,
                      minute: alarm.minute,
                      controller: breatheCtrl,
                    ),
                    const SizedBox(height: 10),
                    // ── Position copy ─────────────────────────────────────
                    _PositionCopy(session: session),
                    const Spacer(flex: 3),
                    // ── Challenge seam ────────────────────────────────────
                    dismissArea,
                    const SizedBox(height: 24),
                    // ── Divider ───────────────────────────────────────────
                    const Divider(
                      color: tok.border08,
                      thickness: 1,
                      height: 1,
                    ),
                    const SizedBox(height: 20),
                    // ── "I'm up" — stop all remaining ─────────────────────
                    GestureDetector(
                      onTap: onStopAll,
                      behavior: HitTestBehavior.opaque,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            "I'm up — stop all $remaining remaining ›",
                            textAlign: TextAlign.center,
                            style: tok.bodyStyle(size: 15, color: _onDawnBody),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'ends the chain for today',
                            textAlign: TextAlign.center,
                            style: tok.captionStyle(color: _onDawnHint),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 28),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ─── Breathing time ───────────────────────────────────────────────────────────

/// The large Clash Display time that breathes (opacity 1.0 ↔ 0.7).
///
/// When [controller] is null (reduced-motion), the time is fully opaque and
/// static. The opacity Tween runs on a [CurvedAnimation] with [Curves.easeInOut]
/// for a smooth inhale/exhale feel at 3.6 s per half-cycle.
class _BreathingTime extends StatelessWidget {
  const _BreathingTime({
    required this.hour,
    required this.minute,
    required this.controller,
  });

  final int hour;
  final int minute;
  final AnimationController? controller;

  @override
  Widget build(BuildContext context) {
    final timeStr = _fmtTime(hour, minute);

    final text = Text(
      timeStr,
      textAlign: TextAlign.center,
      style: tok.displayXl(color: tok.onDawnWarm),
    );

    final ctrl = controller;
    if (ctrl == null) return text;

    final opacity = Tween<double>(begin: 1.0, end: 0.7).animate(
      CurvedAnimation(parent: ctrl, curve: Curves.easeInOut),
    );

    return AnimatedBuilder(
      animation: opacity,
      child: text,
      builder: (_, child) => Opacity(opacity: opacity.value, child: child),
    );
  }
}

// ─── Position copy ────────────────────────────────────────────────────────────

/// "alarm N of M · next HH:MM in X min" body copy.
///
/// The "· next …" clause is omitted when this is the last alarm in the chain
/// ([RingPosition.nextAlarm] is null).
class _PositionCopy extends StatelessWidget {
  const _PositionCopy({required this.session});

  final RingingSession session;

  @override
  Widget build(BuildContext context) {
    final pos = session.position;
    final nextAlarm = pos.nextAlarm;

    // Build the inline span: the next-alarm time inherits tabular-nums so it
    // aligns cleanly with other time strings on the screen.
    final spans = <InlineSpan>[
      TextSpan(text: 'alarm ${pos.index1Based} of ${pos.total}'),
      if (nextAlarm != null) ...[
        const TextSpan(text: ' · next '),
        TextSpan(
          text: _fmtTime(nextAlarm.hour, nextAlarm.minute),
          style: tok.bodyStyle(
            size: 15,
            color: tok.onDawnWarm,
          ).copyWith(fontFeatures: tok.tabularFigures),
        ),
        TextSpan(
          text: ' in '
              '${_minutesUntilNext(session.alarm.timeMinutes, nextAlarm.timeMinutes)}'
              ' min',
        ),
      ],
    ];

    return Text.rich(
      TextSpan(
        style: tok.bodyStyle(size: 15, color: _onDawnBody),
        children: spans,
      ),
      textAlign: TextAlign.center,
    );
  }
}

// ─── Private helpers ─────────────────────────────────────────────────────────

String _fmtTime(int hour, int minute) =>
    '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

/// Minutes from [fromMinutes] to [toMinutes], wrapping at midnight.
int _minutesUntilNext(int fromMinutes, int toMinutes) =>
    (toMinutes - fromMinutes) % 1440;
