/// Shared test double: an in-memory [PermissionGate] for widget / golden tests.
///
/// All statuses start as [PermissionStatus.notGranted] by default; pass named
/// parameters to the constructor to pre-seed any slot as granted.
///
/// The request / open methods mutate internal state synchronously (no real
/// platform calls), so tapping "Allow" in a widget test will flip the status
/// immediately on the next pump.
library;

import 'package:wake/services/permissions_gate.dart';

/// In-memory [PermissionGate] for host-side tests.
class FakePermissionGate implements PermissionGate {
  FakePermissionGate({
    this.notificationsStatus = PermissionStatus.notGranted,
    this.exactAlarmStatus_ = PermissionStatus.notGranted,
    this.batteryOptimizationStatus_ = PermissionStatus.notGranted,
  });

  PermissionStatus notificationsStatus;
  PermissionStatus exactAlarmStatus_;
  PermissionStatus batteryOptimizationStatus_;

  // ── Status reads ──────────────────────────────────────────────────────────

  @override
  Future<PermissionStatus> notificationStatus() async => notificationsStatus;

  @override
  Future<PermissionStatus> exactAlarmStatus() async => exactAlarmStatus_;

  @override
  Future<PermissionStatus> batteryOptimizationStatus() async =>
      batteryOptimizationStatus_;

  // ── Actions ───────────────────────────────────────────────────────────────

  @override
  Future<void> requestNotification() async {
    notificationsStatus = PermissionStatus.granted;
  }

  @override
  Future<void> openExactAlarmSettings() async {
    exactAlarmStatus_ = PermissionStatus.granted;
  }

  @override
  Future<void> openBatteryOptimizationSettings() async {
    batteryOptimizationStatus_ = PermissionStatus.granted;
  }

  /// Whether the fake device reports an OEM autostart manager.
  bool autoStartAvailable_ = false;

  /// How many times [openAutoStartSettings] was called.
  int openAutoStartCalls = 0;

  @override
  Future<bool> autoStartAvailable() async => autoStartAvailable_;

  @override
  Future<void> openAutoStartSettings() async {
    openAutoStartCalls++;
  }

  /// The fake device's Build.MANUFACTURER; null by default.
  String? manufacturer;

  @override
  Future<String?> deviceManufacturer() async => manufacturer;

  /// What [requestCamera] answers; granted by default.
  PermissionStatus cameraStatus = PermissionStatus.granted;

  /// How many times [requestCamera] was called.
  int requestCameraCalls = 0;

  @override
  Future<PermissionStatus> requestCamera() async {
    requestCameraCalls++;
    return cameraStatus;
  }
}
