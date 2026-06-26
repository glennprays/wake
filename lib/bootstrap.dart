/// App startup wiring for Wake's reliability layer.
///
/// Initializes, in order: the Flutter binding, the timezone database, the
/// device's local IANA zone (wall-clock-wins recurrence depends on it —
/// build-spec §4), and the `alarm` plugin backend (which re-arms anything it
/// persisted before the process died). Deliberately minimal — no UI; screens
/// land in later phases.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/services/android_scheduler.dart';

/// Runs the startup sequence. Call once from `main()` before `runApp`.
Future<void> bootstrapWake() async {
  WidgetsFlutterBinding.ensureInitialized();
  tzdata.initializeTimeZones();
  await _setDeviceLocalZone();
  await initAlarmBackend();
}

/// Resolves the device's IANA zone name and pins it as `tz.local` so
/// [tz.TZDateTime] computes the correct absolute instant for a wall-clock alarm.
///
/// Falls back to UTC if the platform can't report a zone; the next
/// timezone/time-change re-arm will recompute against the real zone. Isolated
/// here so a tz-change handler can re-run exactly this step.
Future<void> _setDeviceLocalZone() async {
  try {
    final info = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(info.identifier));
  } catch (_) {
    // 'Etc/UTC' is the canonical IANA name; package:timezone v0.11's compiled
    // data does not index a bare 'UTC' location, so getLocation('UTC') would
    // itself throw — defeating this fallback.
    tz.setLocalLocation(tz.getLocation('Etc/UTC'));
  }
}
