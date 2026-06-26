/// Tap-dismiss action area for the Dawn ringing screen.
///
/// Shows SNOOZE N and STOP buttons arranged vertically. This widget occupies
/// the **challenge seam** slot in [RingingScreen]. Future wake-proof challenges
/// (Math, Shake, Scan) replace this widget at the same call-site by switching
/// on [AlarmGroup.dismissMode] / [AlarmGroup.wakeProofType].
///
/// Seam contract (any widget that replaces this must honour it):
///   • Call [onStop] when the alarm is dismissed (challenge solved or tap STOP).
///   • SNOOZE remains accessible — callers may suppress it only when
///     [AlarmGroup.snoozeEnabled] is false, but never hide stop-all.
///   • Fill the same column slot: between alarm-detail copy and the divider.
library;

import 'package:flutter/material.dart';
import 'package:wake/state/ringing_controller.dart';
import 'package:wake/theme/tokens.dart' as tok;

// On-dawn text at graded opacities (DESIGN_BRIEF §1 "on-dawn text").
const Color _caption = Color.fromARGB(153, 255, 246, 239); // onDawnWarm .60

/// SNOOZE + STOP pair for tap-dismiss mode.
class TapDismissArea extends StatelessWidget {
  const TapDismissArea({
    super.key,
    required this.session,
    required this.onStop,
    required this.onSnooze,
  });

  final RingingSession session;
  final VoidCallback onStop;
  final VoidCallback onSnooze;

  @override
  Widget build(BuildContext context) {
    final snoozeMinutes = session.group.snoozeDuration.inMinutes;
    final pos = session.position;
    final hasNext = pos.nextAlarm != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // ── SNOOZE (outline) ──────────────────────────────────────────────
        SizedBox(
          height: 56,
          child: OutlinedButton(
            onPressed: onSnooze,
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
        const SizedBox(height: 10),
        // ── STOP (filled warm-white) ──────────────────────────────────────
        SizedBox(
          height: 56,
          child: FilledButton(
            onPressed: onStop,
            style: FilledButton.styleFrom(
              backgroundColor: tok.onDawnWarm,
              foregroundColor: tok.onDawnDark,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(tok.radius11)),
              ),
              elevation: 0,
              shadowColor: Colors.transparent,
            ),
            child: Text(
              'STOP',
              style: tok.buttonStyle(size: 13, color: tok.onDawnDark).copyWith(
                letterSpacing: 13 * tok.lsArmedOff,
              ),
            ),
          ),
        ),
        // ── Caption: "silences this alarm only — HH:MM still rings" ───────
        // Omit when this is the last alarm in the chain.
        if (hasNext) ...[
          const SizedBox(height: 8),
          Text(
            'silences this alarm only — '
            '${_fmtTime(pos.nextAlarm!.hour, pos.nextAlarm!.minute)} still rings',
            textAlign: TextAlign.center,
            style: tok.captionStyle(color: _caption),
          ),
        ],
      ],
    );
  }
}

String _fmtTime(int hour, int minute) =>
    '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
