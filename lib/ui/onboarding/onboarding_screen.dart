/// Permissions onboarding screen — shown on first launch only.
///
/// Design source: DESIGN_BRIEF §5 "Permissions (first run)".
///
/// Three numbered rows drive the three Android reliability permissions
/// (build-spec §6). Row actions call into [PermissionsController] which
/// invalidates + re-reads statuses from the injected [PermissionGate].
///
/// "Continue" is enabled once notifications + exact alarms are both granted
/// (battery optimization is recommended but not required). Tapping Continue
/// persists the onboarding flag via [AlarmRepository.setOnboarded] and
/// invalidates [hasCompletedOnboardingProvider], causing [WakeApp] to rebuild
/// and route to [HomeScreen].
///
/// Reduced-motion: no animations on this screen; the design-brief motion
/// entries (breathe, sunrise) are not used here.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wake/services/oem_guidance.dart';
import 'package:wake/services/permissions_gate.dart';
import 'package:wake/state/alarm_repository_provider.dart';
import 'package:wake/state/onboarding_provider.dart';
import 'package:wake/state/permissions_controller.dart';
import 'package:wake/theme/tokens.dart' as tok;
import 'package:wake/ui/widgets/permission_row.dart';

/// First-run permissions screen.
class OnboardingScreen extends ConsumerWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stateAsync = ref.watch(permissionsControllerProvider);
    final controller = ref.read(permissionsControllerProvider.notifier);

    return Scaffold(
      backgroundColor: tok.bgNight,
      body: SafeArea(
        child: Column(
          children: [
            // ── Scrollable content ─────────────────────────────────────
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: tok.screenPaddingH,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 56),
                    // Headline — Clash 600 32 px (DESIGN_BRIEF §2 "Heading")
                    Text(
                      'Three settings so your alarms go off on time',
                      style: tok.heading(),
                    ),
                    const SizedBox(height: 12),
                    // Sub-headline
                    Text(
                      'You only do this once.',
                      style: tok.bodyStyle(size: 15, color: tok.label),
                    ),
                    const SizedBox(height: 44),
                    // ── Permission rows ──────────────────────────────
                    Container(height: 1, color: tok.border08),
                    stateAsync.when(
                      loading: () => const _RowsLoading(),
                      error: (_, _) => const _RowsLoading(),
                      data: (state) => _PermissionRows(
                        state: state,
                        controller: controller,
                      ),
                    ),
                    Container(height: 1, color: tok.border08),
                    const SizedBox(height: 32),
                    // ── Footnote ─────────────────────────────────────
                    Text(
                      'Without them, Android can hold an alarm back until the phone wakes up.',
                      style: tok.captionStyle(),
                    ),
                    const SizedBox(height: 12),
                    // ── Maker-specific background note (none on other phones) ──
                    if (oemGuidanceFor(stateAsync.value?.manufacturer)
                        case final guidance?)
                      _OemNote(guidance: guidance),
                    if (stateAsync.value?.autoStartAvailable ?? false)
                      GestureDetector(
                        onTap: controller.openAutoStartSettings,
                        behavior: HitTestBehavior.opaque,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            'Open autostart settings ›',
                            style: tok.bodyStyle(size: 14, color: tok.label),
                          ),
                        ),
                      ),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ),
            // ── Continue button ────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(
                tok.screenPaddingH,
                0,
                tok.screenPaddingH,
                24,
              ),
              child: stateAsync.when(
                loading: () => const _ContinueButton(canContinue: false),
                error: (_, _) => const _ContinueButton(canContinue: false),
                data: (state) => _ContinueButton(
                  canContinue: state.canContinue,
                  onContinue: () => _onContinue(ref),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onContinue(WidgetRef ref) async {
    final repo = await ref.read(alarmRepositoryProvider.future);
    await repo.setOnboarded();
    ref.invalidate(hasCompletedOnboardingProvider);
  }
}

// ─── Permission rows ──────────────────────────────────────────────────────────

/// The three permission rows rendered when the [PermissionsController] has data.
class _PermissionRows extends StatelessWidget {
  const _PermissionRows({required this.state, required this.controller});

  final PermissionsState state;
  final PermissionsController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        PermissionRow(
          step: 1,
          title: 'Notifications',
          description: 'So the alarm can show up and make sound',
          status: state.notifications,
          onAllow: controller.requestNotification,
        ),
        Container(height: 1, color: tok.border06),
        PermissionRow(
          step: 2,
          title: 'Exact alarms',
          description: 'So it rings at the minute you set',
          status: state.exactAlarm,
          onAllow: controller.openExactAlarmSettings,
        ),
        Container(height: 1, color: tok.border06),
        PermissionRow(
          step: 3,
          title: 'Ignore battery optimization',
          description: 'So Android does not delay it overnight',
          status: state.batteryOptimization,
          onAllow: controller.openBatteryOptimizationSettings,
        ),
      ],
    );
  }
}

/// Placeholder shown while [PermissionsController] is loading (usually < 1
/// frame). Three rows with shimmer-free static layout in the not-granted state.
class _RowsLoading extends StatelessWidget {
  const _RowsLoading();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        PermissionRow(
          step: 1,
          title: 'Notifications',
          description: 'So the alarm can show up and make sound',
          status: PermissionStatus.notGranted,
          onAllow: () {},
        ),
        Container(height: 1, color: tok.border06),
        PermissionRow(
          step: 2,
          title: 'Exact alarms',
          description: 'So it rings at the minute you set',
          status: PermissionStatus.notGranted,
          onAllow: () {},
        ),
        Container(height: 1, color: tok.border06),
        PermissionRow(
          step: 3,
          title: 'Ignore battery optimization',
          description: 'So Android does not delay it overnight',
          status: PermissionStatus.notGranted,
          onAllow: () {},
        ),
      ],
    );
  }
}

// ─── Continue button ──────────────────────────────────────────────────────────

/// Continue CTA.
///
/// Enabled (solid [tok.border50] border + [tok.text]) when [canContinue];
/// disabled (dim [tok.border16] border + [tok.dormant]) otherwise.
class _ContinueButton extends StatelessWidget {
  const _ContinueButton({required this.canContinue, this.onContinue});

  final bool canContinue;
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: OutlinedButton(
        onPressed: canContinue ? onContinue : null,
        style: OutlinedButton.styleFrom(
          foregroundColor: canContinue ? tok.text : tok.dormant,
          backgroundColor: Colors.transparent,
          disabledForegroundColor: tok.dormant,
          side: BorderSide(
            color: canContinue ? tok.border50 : tok.border16,
            width: 1.5,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tok.radius8),
          ),
          textStyle: tok.buttonStyle(size: 14),
          elevation: 0,
          shadowColor: Colors.transparent,
        ),
        child: const Text('Continue'),
      ),
    );
  }
}

// ─── Maker note ───────────────────────────────────────────────────────────────

/// Background-killing steps for this phone's maker. Brightness-only hierarchy:
/// intro and source line in caption gray, steps one step brighter.
class _OemNote extends StatelessWidget {
  const _OemNote({required this.guidance});

  final OemGuidance guidance;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${guidance.brand} phones can close apps in the background. '
            'If an alarm is missed:',
            style: tok.captionStyle(),
          ),
          for (final step in guidance.steps)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '· $step',
                style: tok.captionStyle(color: tok.label),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'dontkillmyapp.com has more for your phone.',
              style: tok.captionStyle(),
            ),
          ),
        ],
      );
}
