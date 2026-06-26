/// Riverpod provider for the app's [AlarmScheduler] instance.
///
/// **This provider has no default body — it MUST be overridden at the
/// [ProviderScope] / [ProviderContainer] level.** By not importing the Android
/// implementation here, the unit-test compile path stays free of
/// `package:alarm` method-channel code (ADR 0001 seam preserved).
///
/// Production override in main.dart / bootstrap:
/// ```dart
/// alarmSchedulerProvider.overrideWith((ref) async {
///   final repo = await ref.watch(alarmRepositoryProvider.future);
///   return AndroidAlarmScheduler(
///     repository: repo,
///     resolveLocation: () => tz.local,
///     exactAlarmGate: const PermissionHandlerExactAlarmGate(),
///   );
/// })
/// ```
///
/// Test override:
/// ```dart
/// alarmSchedulerProvider.overrideWith((ref) => FakeAlarmScheduler())
/// ```
library;

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:wake/services/alarm_scheduler.dart';

part 'alarm_scheduler_provider.g.dart';

@Riverpod(keepAlive: true)
Future<AlarmScheduler> alarmScheduler(Ref ref) async {
  throw UnsupportedError(
    'alarmSchedulerProvider has no default implementation. '
    'Override it: AndroidAlarmScheduler in production, '
    'FakeAlarmScheduler in tests.',
  );
}
