/// One place that turns a failed arm / save / test into a snack bar that
/// points at the fix (voice: errors don't apologize).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wake/services/alarm_scheduler.dart';
import 'package:wake/services/exact_alarm_permission.dart';
import 'package:wake/state/permissions_controller.dart';
import 'package:wake/theme/tokens.dart' as tok;

/// Shows a floating snack bar with [message] (and an optional action).
void showWakeSnack(
  BuildContext context,
  String message, {
  SnackBarAction? action,
}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message, style: tok.bodyStyle(color: tok.text)),
      backgroundColor: tok.surface,
      behavior: SnackBarBehavior.floating,
      action: action,
    ),
  );
}

/// Shows the snack bar for an exception thrown while arming a sequence.
void showArmError(BuildContext context, WidgetRef ref, Exception error) {
  switch (error) {
    case ExactAlarmPermissionException(:final message):
      showWakeSnack(
        context,
        message,
        action: SnackBarAction(
          label: 'Turn it on',
          textColor: tok.accent,
          onPressed: () =>
              ref.read(permissionsGateProvider).openExactAlarmSettings(),
        ),
      );
    case ArmFailedException(:final message):
      showWakeSnack(context, message);
    default:
      showWakeSnack(context, "Can't arm this sequence. Try again.");
  }
}
