import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/recurrence.dart';

void main() {
  late tz.Location ny;

  setUpAll(() {
    tzdata.initializeTimeZones();
    ny = tz.getLocation('America/New_York');
  });

  // ─── Helpers ───────────────────────────────────────────────────────────────

  Alarm alarmAt(int timeMinutes, {int osAlarmId = 1}) =>
      Alarm(id: 'a1', osAlarmId: osAlarmId, timeMinutes: timeMinutes, order: 0);

  AlarmGroup groupWith({
    Set<Weekday> repeatDays = const {},
    DateTime? skipDate,
    int timeMinutes = 360, // 06:00
  }) {
    return AlarmGroup(
      id: 'g1',
      name: 'Morning',
      enabled: true,
      alarms: [alarmAt(timeMinutes)],
      repeatDays: repeatDays,
      skipDate: skipDate,
      createdAt: DateTime.utc(2024),
      updatedAt: DateTime.utc(2024),
    );
  }

  // Lazy constructor — only invoked inside test bodies (after setUpAll), so it
  // never touches `ny` while the test tree is still being declared.
  tz.TZDateTime at(int y, int mo, int d, [int h = 0, int mi = 0]) =>
      tz.TZDateTime(ny, y, mo, d, h, mi);

  tz.TZDateTime fire(
    AlarmGroup group, {
    required tz.TZDateTime now,
  }) =>
      nextFireFor(group.alarms.first, group,
          location: ny, now: now);

  void expectLocal(
    tz.TZDateTime actual,
    int y,
    int mo,
    int d,
    int h,
    int mi,
  ) {
    expect(actual.location, ny);
    expect(actual.year, y, reason: 'year');
    expect(actual.month, mo, reason: 'month');
    expect(actual.day, d, reason: 'day');
    expect(actual.hour, h, reason: 'hour');
    expect(actual.minute, mi, reason: 'minute');
  }

  // ─── One-shot (empty repeatDays) ────────────────────────────────────────────

  group('one-shot', () {
    test('today when the time is strictly after now', () {
      // 2024-06-10 is a Monday.
      final next = fire(groupWith(), now: at(2024, 6, 10, 5, 0));
      expectLocal(next, 2024, 6, 10, 6, 0);
    });

    test('tomorrow when the time has already passed today', () {
      final next = fire(groupWith(), now: at(2024, 6, 10, 7, 0));
      expectLocal(next, 2024, 6, 11, 6, 0);
    });

    test('tomorrow when the time equals now (strictly-after boundary)', () {
      final next = fire(groupWith(), now: at(2024, 6, 10, 6, 0));
      expectLocal(next, 2024, 6, 11, 6, 0);
    });
  });

  // ─── Repeating ──────────────────────────────────────────────────────────────

  group('repeating', () {
    // weekday -> expected day-of-month within the 06-10..06-16 week, anchored
    // at Monday 2024-06-10 05:00 (today's 06:00 is still in future).
    const expectedDay = <Weekday, int>{
      Weekday.monday: 10,
      Weekday.tuesday: 11,
      Weekday.wednesday: 12,
      Weekday.thursday: 13,
      Weekday.friday: 14,
      Weekday.saturday: 15,
      Weekday.sunday: 16,
    };

    for (final entry in expectedDay.entries) {
      test('single repeat day ${entry.key.name} selects the right date', () {
        final next = fire(groupWith(repeatDays: {entry.key}),
            now: at(2024, 6, 10, 5, 0));
        expectLocal(next, 2024, 6, entry.value, 6, 0);
        // Dart weekday 1..7 maps to Weekday.values[0..6].
        expect(Weekday.values[next.weekday - 1], entry.key);
      });
    }

    test('today is a repeat day but the time passed → next week', () {
      // Monday, past 06:00.
      final next = fire(groupWith(repeatDays: {Weekday.monday}),
          now: at(2024, 6, 10, 7, 0));
      expectLocal(next, 2024, 6, 17, 6, 0); // following Monday
    });

    test('today is a repeat day and the time is still future → today', () {
      final next = fire(groupWith(repeatDays: {Weekday.monday}),
          now: at(2024, 6, 10, 5, 0));
      expectLocal(next, 2024, 6, 10, 6, 0);
    });

    test('custom multi-day set picks the soonest upcoming day', () {
      final next = fire(
        groupWith(repeatDays: {Weekday.monday, Weekday.thursday}),
        now: at(2024, 6, 11, 12, 0), // Tuesday noon
      );
      expectLocal(next, 2024, 6, 13, 6, 0); // Thursday
    });

    test('custom multi-day set fires today when today qualifies', () {
      final next = fire(
        groupWith(repeatDays: {Weekday.monday, Weekday.thursday}),
        now: at(2024, 6, 10, 5, 0),
      );
      expectLocal(next, 2024, 6, 10, 6, 0); // Monday today
    });
  });

  // ─── skipDate ───────────────────────────────────────────────────────────────

  group('skipDate', () {
    test('one-shot: skip today rolls to tomorrow', () {
      final next = fire(
        groupWith(skipDate: DateTime.utc(2024, 6, 10)),
        now: at(2024, 6, 10, 5, 0),
      );
      expectLocal(next, 2024, 6, 11, 6, 0);
    });

    test('repeating: skip the only candidate rolls to next week', () {
      final next = fire(
        groupWith(
          repeatDays: {Weekday.monday},
          skipDate: DateTime.utc(2024, 6, 10),
        ),
        now: at(2024, 6, 10, 5, 0), // Monday
      );
      expectLocal(next, 2024, 6, 17, 6, 0);
    });

    test('a non-matching skipDate does not skip the occurrence', () {
      final next = fire(
        groupWith(skipDate: DateTime.utc(2024, 6, 9)),
        now: at(2024, 6, 10, 5, 0),
      );
      expectLocal(next, 2024, 6, 10, 6, 0);
    });
  });

  // ─── DST — wall-clock wins ──────────────────────────────────────────────────

  group('DST spring-forward (America/New_York 2024-03-10)', () {
    test('06:00 holds wall-clock; resolves to 10:00 UTC (EDT, UTC-4)', () {
      // 01:00 EST, before the 02:00 gap.
      final next = fire(groupWith(), now: at(2024, 3, 10, 1, 0));
      expectLocal(next, 2024, 3, 10, 6, 0);
      expect(next.toUtc(), DateTime.utc(2024, 3, 10, 10, 0));
    });

    test('the day before, 06:00 resolves to 11:00 UTC (EST, UTC-5)', () {
      final next = fire(groupWith(), now: at(2024, 3, 9, 1, 0));
      expectLocal(next, 2024, 3, 9, 6, 0);
      // Same wall-clock, UTC one hour later than the DST day → wall-clock wins.
      expect(next.toUtc(), DateTime.utc(2024, 3, 9, 11, 0));
    });
  });

  group('DST fall-back (America/New_York 2024-11-03)', () {
    test('06:00 holds wall-clock; resolves to 11:00 UTC (EST, UTC-5)', () {
      final next = fire(groupWith(), now: at(2024, 11, 3, 0, 30));
      expectLocal(next, 2024, 11, 3, 6, 0);
      expect(next.toUtc(), DateTime.utc(2024, 11, 3, 11, 0));
    });

    test('the day before, 06:00 resolves to 10:00 UTC (EDT, UTC-4)', () {
      final next = fire(groupWith(), now: at(2024, 11, 2, 0, 30));
      expectLocal(next, 2024, 11, 2, 6, 0);
      expect(next.toUtc(), DateTime.utc(2024, 11, 2, 10, 0));
    });
  });

  // ─── now in another zone is normalized into location ────────────────────────

  test('a now constructed in another zone is normalized into location', () {
    // 2024-06-10 09:30 UTC == 05:30 EDT — today's 06:00 NY is still future.
    final nowUtc = tz.TZDateTime.utc(2024, 6, 10, 9, 30);
    final next =
        nextFireFor(alarmAt(360), groupWith(), location: ny, now: nowUtc);
    expectLocal(next, 2024, 6, 10, 6, 0);
  });
}
