/// Riverpod state for Wake's three required Android permissions.
///
/// [permissionsGateProvider] must be overridden at the [ProviderScope] level:
///   - Production: [PermissionHandlerGate]
///   - Tests / goldens: [FakePermissionGate]
///
/// [PermissionsController] is an [AsyncNotifier] that reads all three
/// statuses from the gate on [build] and exposes mutation methods that invoke
/// the gate action then reload statuses.
library;

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:wake/services/permissions_gate.dart';

part 'permissions_controller.g.dart';

/// Immutable snapshot of the three permissions Wake needs at runtime.
class PermissionsState {
  const PermissionsState({
    required this.notifications,
    required this.exactAlarm,
    required this.batteryOptimization,
    this.autoStartAvailable = false,
    this.manufacturer,
  });

  final PermissionStatus notifications;
  final PermissionStatus exactAlarm;
  final PermissionStatus batteryOptimization;

  /// The device has an OEM autostart manager worth pointing at.
  final bool autoStartAvailable;

  /// Android's Build.MANUFACTURER, or null when unknown.
  final String? manufacturer;

  /// True when the two essential permissions (notifications + exact alarms)
  /// are both granted.
  ///
  /// Battery optimization is strongly recommended (alarm reliability) but does
  /// not block Continue — the user may still grant it later.
  bool get canContinue =>
      notifications == PermissionStatus.granted &&
      exactAlarm == PermissionStatus.granted;

  PermissionsState copyWith({
    PermissionStatus? notifications,
    PermissionStatus? exactAlarm,
    PermissionStatus? batteryOptimization,
    bool? autoStartAvailable,
    String? manufacturer,
  }) =>
      PermissionsState(
        notifications: notifications ?? this.notifications,
        exactAlarm: exactAlarm ?? this.exactAlarm,
        batteryOptimization: batteryOptimization ?? this.batteryOptimization,
        autoStartAvailable: autoStartAvailable ?? this.autoStartAvailable,
        manufacturer: manufacturer ?? this.manufacturer,
      );
}

/// The [PermissionGate] injected into [PermissionsController].
///
/// **Must be overridden** — no default implementation (throws on access).
/// Production: `permissionsGateProvider.overrideWith((ref) => const PermissionHandlerGate())`
/// Tests: `permissionsGateProvider.overrideWith((ref) => FakePermissionGate())`
@Riverpod(keepAlive: true)
PermissionGate permissionsGate(Ref ref) {
  throw UnsupportedError(
    'permissionsGateProvider has no default implementation. '
    'Override with PermissionHandlerGate in production and '
    'FakePermissionGate in tests.',
  );
}

/// Async notifier for Wake's three required permissions.
///
/// [build] reads all three statuses from [permissionsGateProvider] in
/// parallel, returning a settled [PermissionsState].
///
/// Mutation methods route to the gate action then call [invalidateSelf] so
/// the next [build] re-reads the (potentially updated) OS status.
@riverpod
class PermissionsController extends _$PermissionsController {
  @override
  Future<PermissionsState> build() async {
    final gate = ref.read(permissionsGateProvider);
    final (notifications, exactAlarm, battery, autoStart, manufacturer) =
        await (
      gate.notificationStatus(),
      gate.exactAlarmStatus(),
      gate.batteryOptimizationStatus(),
      gate.autoStartAvailable(),
      gate.deviceManufacturer(),
    ).wait;
    return PermissionsState(
      notifications: notifications,
      exactAlarm: exactAlarm,
      batteryOptimization: battery,
      autoStartAvailable: autoStart,
      manufacturer: manufacturer,
    );
  }

  /// Requests notification permission (runtime dialog on Android 13+).
  Future<void> requestNotification() async {
    await ref.read(permissionsGateProvider).requestNotification();
    ref.invalidateSelf();
    await future;
  }

  /// Routes to the system "Alarms & reminders" setting (Android 12+).
  Future<void> openExactAlarmSettings() async {
    await ref.read(permissionsGateProvider).openExactAlarmSettings();
    ref.invalidateSelf();
    await future;
  }

  /// Opens the OEM autostart manager. Nothing to re-read: Android exposes no
  /// status for it.
  Future<void> openAutoStartSettings() =>
      ref.read(permissionsGateProvider).openAutoStartSettings();

  /// Routes to the battery-optimization settings page (Play-compliant).
  Future<void> openBatteryOptimizationSettings() async {
    await ref.read(permissionsGateProvider).openBatteryOptimizationSettings();
    ref.invalidateSelf();
    await future;
  }
}
