/// NextAlarmIndicator — reads [nextAlarmProvider] and renders the home-screen
/// "next alarm" banner per DESIGN_BRIEF §5.
///
/// Variants:
///   "NEXT IN 6H 24M"    — armed, fires within 24 h (relative countdown)
///   "NEXT SAT 08:00"    — armed, fires 24 h+ away (day-of-week + local time)
///   "NO SEQUENCE ARMED" — nothing armed / provider null
///
/// All strings are uppercase with .12 em tracking on the eyebrow ("NEXT IN")
/// and tabular-nums on all time figures.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/state/clock_provider.dart';
import 'package:wake/state/next_alarm_provider.dart';
import 'package:wake/theme/tokens.dart' as tok;

class NextAlarmIndicator extends ConsumerWidget {
  const NextAlarmIndicator({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(minuteTickProvider);
    final nextAlarm = ref.watch(nextAlarmProvider);
    // Use the same injected clock the provider used to compute fireAtUtc, so
    // the countdown is consistent (and deterministic under test/goldens) rather
    // than mixing in a real-time DateTime.now().
    final now = ref.watch(clockProvider)().toUtc();
    // Use the injected timezone location so the absolute banner (24 h+) renders
    // wall time in the configured zone rather than the host's system locale.
    final location = ref.watch(timezoneLocationProvider)();
    return _IndicatorContent(nextAlarm: nextAlarm, now: now, location: location);
  }
}

/// Pure display widget — accepts [NextAlarm?], the current instant, and the
/// timezone location directly so it is testable without providers.
class _IndicatorContent extends StatelessWidget {
  const _IndicatorContent({
    required this.nextAlarm,
    required this.now,
    required this.location,
  });

  final NextAlarm? nextAlarm;

  /// Current instant (UTC) from the injected clock — never `DateTime.now()`.
  final DateTime now;

  /// Timezone location from [timezoneLocationProvider] — used by
  /// [_AbsoluteBanner] to convert [NextAlarm.fireAtUtc] to wall time.
  final tz.Location location;

  @override
  Widget build(BuildContext context) {
    if (nextAlarm == null) {
      return _NoAlarmBanner();
    }
    final delta = nextAlarm!.fireAtUtc.difference(now);
    if (delta.isNegative) {
      // All alarms fired — treat as nothing armed for display purposes.
      return _NoAlarmBanner();
    }
    if (delta.inHours < 24) {
      return _RelativeBanner(delta: delta);
    }
    return _AbsoluteBanner(fireAtUtc: nextAlarm!.fireAtUtc, location: location);
  }
}

// ─── Banner variants ──────────────────────────────────────────────────────────

class _NoAlarmBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return _BannerShell(
      child: Text(
        'NO SEQUENCE ARMED',
        style: tok.nextInLabel(color: tok.dormant),
      ),
    );
  }
}

class _RelativeBanner extends StatelessWidget {
  const _RelativeBanner({required this.delta});

  final Duration delta;

  @override
  Widget build(BuildContext context) {
    final hours = delta.inHours;
    final minutes = delta.inMinutes.remainder(60);
    final timeString = '${hours}H ${minutes.toString().padLeft(2, '0')}M';
    return _BannerShell(
      child: RichText(
        text: TextSpan(
          children: [
            TextSpan(
              text: 'NEXT IN ',
              style: tok.nextInLabel(color: tok.dormant),
            ),
            TextSpan(
              text: timeString,
              style: tok.nextInLabel(color: tok.text).copyWith(
                    fontFamily: 'ClashDisplay',
                    fontWeight: FontWeight.w600,
                    fontFeatures: tok.tabularFigures,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AbsoluteBanner extends StatelessWidget {
  const _AbsoluteBanner({required this.fireAtUtc, required this.location});

  final DateTime fireAtUtc;

  /// Timezone location injected from [timezoneLocationProvider] — used to
  /// convert [fireAtUtc] to wall time consistently with the rest of Home.
  final tz.Location location;

  static const _days = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

  @override
  Widget build(BuildContext context) {
    final local = tz.TZDateTime.from(fireAtUtc, location);
    final dayAbbr = _days[local.weekday - 1];
    final h = local.hour.toString().padLeft(2, '0');
    final m = local.minute.toString().padLeft(2, '0');
    final timeString = '$dayAbbr $h:$m';

    return _BannerShell(
      child: RichText(
        text: TextSpan(
          children: [
            TextSpan(
              text: 'NEXT ',
              style: tok.nextInLabel(color: tok.dormant),
            ),
            TextSpan(
              text: timeString,
              style: tok.nextInLabel(color: tok.text).copyWith(
                    fontFamily: 'ClashDisplay',
                    fontWeight: FontWeight.w600,
                    fontFeatures: tok.tabularFigures,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shared layout shell — centers the child horizontally with top/bottom space.
class _BannerShell extends StatelessWidget {
  const _BannerShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: child,
    );
  }
}
