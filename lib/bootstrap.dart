/// App startup wiring for Wake's reliability layer.
///
/// Initializes, in order: the Flutter binding, the timezone database, the
/// device's local IANA zone (wall-clock-wins recurrence depends on it —
/// build-spec §4), and the `alarm` plugin backend (which re-arms anything it
/// persisted before the process died). Deliberately minimal — no UI; screens
/// land in later phases.
library;

import 'package:flutter/widgets.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:wake/services/android_scheduler.dart';
import 'package:wake/services/device_zone.dart';

/// Runs the startup sequence. Call once from `main()` before `runApp`.
Future<void> bootstrapWake() async {
  WidgetsFlutterBinding.ensureInitialized();
  tzdata.initializeTimeZones();
  await refreshDeviceLocalZone();
  await initAlarmBackend();
}
