/// Exact-alarm permission gate (build-spec §6, ADR 0003).
///
/// Android 12+ requires the "Alarms & reminders" capability for
/// `setAlarmClock()` / exact `AlarmManager` scheduling. When it is off, arming
/// MUST be blocked with a fix-pointing error rather than silently scheduling an
/// alarm the OS will refuse. The decision logic lives here as pure functions
/// over an injected [ExactAlarmGate], so the arm-flow stays host-testable; the
/// only platform-touching code is [PermissionHandlerExactAlarmGate].
library;

import 'package:permission_handler/permission_handler.dart';

/// Raised when arming is attempted without the exact-alarm capability.
///
/// [message] points the user straight at the fix (build-spec voice: name the
/// action, sentence case, no exclamation, no emoji) so the UI can surface it
/// verbatim next to a "Open settings" action.
class ExactAlarmPermissionException implements Exception {
  const ExactAlarmPermissionException();

  /// User-facing copy pointing at the exact setting to toggle.
  String get message =>
      'Exact alarms are off. Turn on "Alarms & reminders" for Wake in '
      'Android settings, then arm again.';

  @override
  String toString() => 'ExactAlarmPermissionException: $message';
}

/// The capability the arm-flow needs: can we schedule exact alarms, and a way
/// to route the user to the system setting to fix it.
///
/// Injected into the scheduler so the gating decision is testable with a fake;
/// the real implementation ([PermissionHandlerExactAlarmGate]) is the sole
/// place that calls the platform.
abstract interface class ExactAlarmGate {
  /// Whether the OS will currently honor exact alarms
  /// (`AlarmManager.canScheduleExactAlarms()`). Always true below Android 12.
  Future<bool> canScheduleExactAlarms();

  /// Routes the user to the system "Alarms & reminders" setting so they can
  /// grant the capability. A no-op below Android 12 (always granted there).
  Future<void> openSettings();
}

/// Throws [ExactAlarmPermissionException] when arming must be blocked.
///
/// Pure decision logic over [gate]; the arm-flow calls this before scheduling
/// so a missing capability fails loudly with a fix-pointing error instead of
/// queuing alarms the OS will drop (build-spec §6).
Future<void> requireExactAlarmPermission(ExactAlarmGate gate) async {
  if (!await gate.canScheduleExactAlarms()) {
    throw const ExactAlarmPermissionException();
  }
}

/// `permission_handler`-backed [ExactAlarmGate]. Platform-only — not
/// host-testable (the status/request calls go over a method channel), so it
/// stays a thin shell with no logic of its own.
class PermissionHandlerExactAlarmGate implements ExactAlarmGate {
  const PermissionHandlerExactAlarmGate();

  @override
  Future<bool> canScheduleExactAlarms() async {
    // On Android < 12 `scheduleExactAlarm` reports granted; on 12+ it mirrors
    // `canScheduleExactAlarms()`. `.request()` (in [openSettings]) is what
    // routes to the system page on 12+.
    final status = await Permission.scheduleExactAlarm.status;
    return status.isGranted;
  }

  @override
  Future<void> openSettings() async {
    // On Android 12+ this launches ACTION_REQUEST_SCHEDULE_EXACT_ALARM (the
    // system "Alarms & reminders" page for this app). Below 12 it resolves as
    // already-granted and is effectively a no-op.
    await Permission.scheduleExactAlarm.request();
  }
}
