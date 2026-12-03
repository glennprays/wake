/// Permission gate abstraction for Wake's onboarding flow.
///
/// Android requires three permissions for reliable alarm firing:
///   1. Notifications — runtime request via [Permission.notification].
///   2. Exact alarms — route to the "Alarms & reminders" system setting
///      (Android 12+). Uses the existing [ExactAlarmGate].
///   3. Battery optimization — route to the app-settings page so the user can
///      toggle the exemption there. Play-compliant: not an auto-prompt dialog
///      (.claude/rules/android-native.md).
///
/// The abstract [PermissionGate] is injected into [PermissionsController] so
/// the onboarding screen is host-testable without any platform method channels;
/// [PermissionHandlerGate] is the sole platform-touching implementation.
library;

import 'package:auto_start_flutter/auto_start_flutter.dart' as autostart;
import 'package:permission_handler/permission_handler.dart';
import 'package:wake/services/exact_alarm_permission.dart';

/// Two-value status for each permission slot.
enum PermissionStatus {
  /// The OS will honour requests for this capability.
  granted,

  /// The capability is currently off; the user must enable it.
  notGranted,
}

/// The three status reads and four open/request actions the onboarding flow
/// needs.
///
/// Injected into [PermissionsController]; never imported by widgets directly.
abstract interface class PermissionGate {
  Future<PermissionStatus> notificationStatus();

  /// Triggers the runtime notifications permission dialog (Android 13+).
  Future<void> requestNotification();

  Future<PermissionStatus> exactAlarmStatus();

  /// Routes to the system "Alarms & reminders" setting page for this app.
  Future<void> openExactAlarmSettings();

  Future<PermissionStatus> batteryOptimizationStatus();

  /// Routes to the app info page where the user can change the battery
  /// optimization exemption.
  ///
  /// Play-compliant: navigates to a settings page rather than triggering the
  /// automatic REQUEST_IGNORE_BATTERY_OPTIMIZATIONS dialog.
  Future<void> openBatteryOptimizationSettings();

  /// Whether this device has an OEM autostart manager (Xiaomi, Oppo, …).
  Future<bool> autoStartAvailable();

  /// Opens the OEM autostart manager.
  Future<void> openAutoStartSettings();

  /// Android's Build.MANUFACTURER, or null when it cannot be read.
  Future<String?> deviceManufacturer();

  /// Asks for CAMERA (scan dismiss only — requested lazily, never at
  /// install). When Android will no longer show the dialog, opens the app's
  /// settings page instead so the user can turn it on there.
  Future<PermissionStatus> requestCamera();
}

/// `permission_handler`-backed [PermissionGate].
///
/// Platform-only — not host-testable. Contains no logic; all decision logic
/// lives in [PermissionsController]. The [ExactAlarmGate] is injected so the
/// scheduling seam is reused consistently.
class PermissionHandlerGate implements PermissionGate {
  const PermissionHandlerGate({ExactAlarmGate? exactAlarmGate})
      : _exactAlarmGate =
            exactAlarmGate ?? const PermissionHandlerExactAlarmGate();

  final ExactAlarmGate _exactAlarmGate;

  @override
  Future<PermissionStatus> notificationStatus() async {
    final s = await Permission.notification.status;
    return s.isGranted ? PermissionStatus.granted : PermissionStatus.notGranted;
  }

  @override
  Future<void> requestNotification() async {
    await Permission.notification.request();
  }

  @override
  Future<PermissionStatus> exactAlarmStatus() async {
    final ok = await _exactAlarmGate.canScheduleExactAlarms();
    return ok ? PermissionStatus.granted : PermissionStatus.notGranted;
  }

  @override
  Future<void> openExactAlarmSettings() =>
      _exactAlarmGate.openSettings();

  @override
  Future<PermissionStatus> batteryOptimizationStatus() async {
    final s = await Permission.ignoreBatteryOptimizations.status;
    return s.isGranted ? PermissionStatus.granted : PermissionStatus.notGranted;
  }

  @override
  Future<void> openBatteryOptimizationSettings() async {
    // Opens the app's system settings page (ACTION_APPLICATION_DETAILS_SETTINGS)
    // where the user can navigate to Battery → Battery optimization and grant the
    // exemption. This is Play-compliant; the auto-prompt dialog
    // (REQUEST_IGNORE_BATTERY_OPTIMIZATIONS) is deliberately not used here.
    await openAppSettings();
  }

  @override
  Future<bool> autoStartAvailable() async {
    try {
      return await autostart.isAutoStartAvailable ?? false;
    } catch (_) {
      // Unsupported OEM or plugin failure: no autostart route to offer.
      return false;
    }
  }

  @override
  Future<void> openAutoStartSettings() async {
    try {
      await autostart.getAutoStartPermission();
    } catch (_) {
      // The OEM screen could not be opened; the note above still applies.
    }
  }

  @override
  Future<String?> deviceManufacturer() async {
    try {
      return await autostart.getDeviceManufacturer();
    } catch (_) {
      // Unreadable maker: no maker-specific note.
      return null;
    }
  }

  @override
  Future<PermissionStatus> requestCamera() async {
    final s = await Permission.camera.request();
    if (s.isPermanentlyDenied) await openAppSettings();
    return s.isGranted ? PermissionStatus.granted : PermissionStatus.notGranted;
  }
}
