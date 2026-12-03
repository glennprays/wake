/// Pins `tz.local` to the device's current IANA zone.
library;

import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/timezone.dart' as tz;

/// Resolves the device's IANA zone name and pins it as `tz.local` so
/// [tz.TZDateTime] computes the correct absolute instant for a wall-clock
/// alarm. Run at startup and again before reconciling after a zone change.
///
/// Falls back to UTC if the platform can't report a zone; the next
/// time/zone-change reconcile recomputes against the real zone.
Future<void> refreshDeviceLocalZone() async {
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
