import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/theme/tokens.dart' as tok;
import 'package:wake/bootstrap.dart';
import 'package:wake/services/android_scheduler.dart';
import 'package:wake/services/device_zone.dart';
import 'package:wake/services/exact_alarm_permission.dart';
import 'package:wake/services/permissions_gate.dart';
import 'package:wake/services/system_events.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/state/group_list_provider.dart';
import 'package:wake/state/onboarding_provider.dart';
import 'package:wake/state/permissions_controller.dart';
import 'package:wake/state/ring_coordinator.dart';
import 'package:wake/state/ringing_controller.dart';
import 'package:wake/state/system_events_provider.dart';
import 'package:wake/theme/app_theme.dart';
import 'package:wake/ui/home/home_screen.dart';
import 'package:wake/ui/onboarding/onboarding_screen.dart';
import 'package:wake/ui/ringing/ringing_screen.dart';

Future<void> main() async {
  await bootstrapWake();
  runApp(
    ProviderScope(
      overrides: [
        // The scheduler MUST be overridden; the default body throws.
        // See lib/state/alarm_scheduler_provider.dart.
        alarmSchedulerProvider.overrideWith(
          (ref) async => AndroidAlarmScheduler(
            resolveLocation: () => tz.local,
            exactAlarmGate: const PermissionHandlerExactAlarmGate(),
          ),
        ),
        // The permissions gate MUST be overridden; the default body throws.
        // Production: PermissionHandlerGate wrapping permission_handler calls.
        permissionsGateProvider.overrideWith(
          (ref) => const PermissionHandlerGate(),
        ),
        // Time / zone / app-update / permission changes from the native
        // receiver. The zone is re-read before each reconcile.
        systemEventSourceProvider.overrideWith(
          (ref) => () => platformSystemEvents().asyncMap((action) async {
                await refreshDeviceLocalZone();
                return action;
              }),
        ),
      ],
      child: const WakeApp(),
    ),
  );
}

/// Root of the Wake widget tree.
///
/// Starts the [ringCoordinatorProvider] (ring bridge + reconcile) and overlays
/// [RingingScreen] above the app navigator while a session is active, so a
/// ring shows over any route, the onboarding gate or a cold start. Resuming
/// the app reconciles the schedule.
///
/// Reads [hasCompletedOnboardingProvider] to decide the initial route:
///   - not completed → [OnboardingScreen] (first-run permissions flow)
///   - completed     → [HomeScreen]
///
/// First-run gating approach: a persisted boolean stored in the Hive meta box
/// via [AlarmRepository.setOnboarded]. Chosen over [SharedPreferences] because
/// Hive is already the sole persistence layer in the project (no extra dep).
/// The flag is write-once; revoking a permission later does not re-show
/// onboarding (the user must visit device Settings manually), which avoids a
/// confusing mid-session interruption.
class WakeApp extends ConsumerStatefulWidget {
  const WakeApp({super.key});

  @override
  ConsumerState<WakeApp> createState() => _WakeAppState();
}

class _WakeAppState extends ConsumerState<WakeApp> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.read(groupListProvider.notifier).reconcile(),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(ringCoordinatorProvider);
    final ringing = ref.watch(
      ringingControllerProvider.select((s) => s?.isActive ?? false),
    );
    return MaterialApp(
      title: 'Wake',
      debugShowCheckedModeBanner: false,
      // Dark theme only — grayscale at rest.
      theme: buildWakeTheme(),
      darkTheme: buildWakeTheme(),
      themeMode: ThemeMode.dark,
      home: const _AppRoot(),
      builder: (context, child) => Stack(
        children: [
          child!,
          if (ringing) const RingingScreen(),
        ],
      ),
    );
  }
}

/// Consumes [hasCompletedOnboardingProvider] and routes to the correct screen.
class _AppRoot extends ConsumerWidget {
  const _AppRoot();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final onboarded = ref.watch(hasCompletedOnboardingProvider);
    return onboarded.when(
      // Show a plain bgNight scaffold while the Hive box opens (< 1 frame
      // in practice — avoids a flash of wrong content).
      loading: () => const Scaffold(
        backgroundColor: tok.bgNight,
      ),
      // Fail open: if the flag can't be read, go straight to Home rather than
      // looping in onboarding.
      error: (_, _) => const HomeScreen(),
      data: (done) => done ? const HomeScreen() : const OnboardingScreen(),
    );
  }
}
