/// Pure, DST-correct next-fire computation (build-spec §2/§4).
///
/// Wall-clock wins: a 06:00 alarm means local 06:00 every day, even across a
/// DST spring-forward or fall-back — the resulting UTC instant shifts, the
/// wall-clock does not. Achieved with `tz.TZDateTime`, which resolves a
/// wall-clock time in a [tz.Location] to the correct absolute instant.
///
/// Functions are pure and host-testable: callers inject the [tz.Location] and a
/// [tz.TZDateTime] `now` — never `DateTime.now()` from inside here.
library;

import 'package:timezone/timezone.dart' as tz;
import 'package:wake/models/alarm_models.dart';

/// Upper bound on the forward scan, in days.
///
/// A weekly-recurring alarm whose only candidate is removed by a [skipDate]
/// lands at most two weeks out (the skipped occurrence at +7, the next at +14),
/// so 14 covers every valid case. One-shots resolve within ~2 days.
const int _maxScanDays = 14;

/// The next wall-clock occurrence of [alarm]'s time, strictly after [now].
///
/// Resolution (build-spec §4):
/// - **One-shot** (`group.repeatDays` empty): today at the alarm's time if
///   strictly after [now], else tomorrow.
/// - **Repeating** (`repeatDays` non-empty): the soonest day in `repeatDays` at
///   the alarm's time that is strictly after [now] — today counts when today's
///   weekday is in the set and the time is still in the future.
/// - **[AlarmGroup.skipDate]**: a candidate whose local calendar date matches
///   the skip date is skipped; the next valid occurrence is returned. (Clearing
///   a consumed skipDate is the repository's job — this never schedules on it.)
///
/// [now] may be in any [tz.Location]; it is normalized into [location] before
/// computing wall-clock candidates, so the returned instant is always a
/// [tz.TZDateTime] in [location].
tz.TZDateTime nextFireFor(
  Alarm alarm,
  AlarmGroup group, {
  required tz.Location location,
  required tz.TZDateTime now,
}) {
  final localNow = tz.TZDateTime.from(now, location);
  final hour = alarm.hour;
  final minute = alarm.minute;
  final repeatDays = group.repeatDays;

  // skipDate is a calendar date. The model persists it as UTC midnight, so its
  // UTC year/month/day are the intended date; compare against each candidate's
  // local (in-[location]) date.
  final skip = group.skipDate?.toUtc();

  for (var offset = 0; offset <= _maxScanDays; offset++) {
    // Build the candidate by calendar arithmetic via the constructor (not by
    // adding a Duration, which would be wrong across a DST boundary). The
    // constructor normalizes an overflowing day and resolves wall-clock → UTC.
    final candidate = tz.TZDateTime(
      location,
      localNow.year,
      localNow.month,
      localNow.day + offset,
      hour,
      minute,
    );

    if (!candidate.isAfter(localNow)) continue;

    if (repeatDays.isNotEmpty &&
        !repeatDays.contains(_weekdayOf(candidate))) {
      continue;
    }

    if (skip != null &&
        candidate.year == skip.year &&
        candidate.month == skip.month &&
        candidate.day == skip.day) {
      continue;
    }

    return candidate;
  }

  // Unreachable for valid inputs (a non-empty repeatDays always has a match
  // within 14 days; a one-shot within 2). Defensive only.
  throw StateError(
    'No valid fire instant within $_maxScanDays days for alarm "${alarm.id}".',
  );
}

/// Maps a [tz.TZDateTime]'s `weekday` (Dart: 1=Mon..7=Sun) to the model's
/// [Weekday] enum (index 0=monday..6=sunday).
Weekday _weekdayOf(tz.TZDateTime dt) => Weekday.values[dt.weekday - 1];
