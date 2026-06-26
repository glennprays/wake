import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/bootstrap.dart';
import 'package:wake/services/android_scheduler.dart';
import 'package:wake/services/exact_alarm_permission.dart';
import 'package:wake/state/alarm_repository_provider.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/theme/app_theme.dart';
import 'package:wake/ui/home/home_screen.dart';

Future<void> main() async {
  await bootstrapWake();
  runApp(
    ProviderScope(
      overrides: [
        // The scheduler MUST be overridden; the default body throws.
        // See lib/state/alarm_scheduler_provider.dart.
        alarmSchedulerProvider.overrideWith((ref) async {
          final repo = await ref.watch(alarmRepositoryProvider.future);
          return AndroidAlarmScheduler(
            repository: repo,
            resolveLocation: () => tz.local,
            exactAlarmGate: const PermissionHandlerExactAlarmGate(),
          );
        }),
      ],
      child: const WakeApp(),
    ),
  );
}

/// Root of the Wake widget tree.
class WakeApp extends StatelessWidget {
  const WakeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Wake',
      debugShowCheckedModeBanner: false,
      // Dark theme only — grayscale at rest.
      theme: buildWakeTheme(),
      darkTheme: buildWakeTheme(),
      themeMode: ThemeMode.dark,
      home: const HomeScreen(),
    );
  }
}
