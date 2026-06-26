/// Unit tests for [ringPositionFor] — pure chain-position helper.
///
/// TDD: first/middle/last positions, single-alarm group, unsorted input,
/// unknown id guard.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/ring_position.dart';

// ─── Helpers ──────────────────────────────────────────────────────────────────

Alarm _alarm(String id, int timeMinutes, {int osAlarmId = 1}) => Alarm(
      id: id,
      osAlarmId: osAlarmId,
      timeMinutes: timeMinutes,
      order: 0,
    );

AlarmGroup _group(List<Alarm> alarms) => AlarmGroup(
      id: 'g1',
      name: 'test group',
      alarms: alarms,
      createdAt: DateTime.utc(2025),
      updatedAt: DateTime.utc(2025),
    );

// ─── Tests ────────────────────────────────────────────────────────────────────

void main() {
  group('ringPositionFor', () {
    test('single-alarm group: index 1 of 1, no next alarm', () {
      final a = _alarm('a', 360); // 06:00
      final group = _group([a]);

      final pos = ringPositionFor(group, 'a');

      expect(pos.index1Based, 1);
      expect(pos.total, 1);
      expect(pos.nextAlarm, isNull);
    });

    test('first in chain: index 1, nextAlarm is the second alarm', () {
      final a = _alarm('a', 360); // 06:00
      final b = _alarm('b', 367); // 06:07
      final c = _alarm('c', 373); // 06:13
      final group = _group([a, b, c]);

      final pos = ringPositionFor(group, 'a');

      expect(pos.index1Based, 1);
      expect(pos.total, 3);
      expect(pos.nextAlarm?.id, 'b');
    });

    test('middle of chain: correct index and next alarm', () {
      final a = _alarm('a', 360);
      final b = _alarm('b', 367);
      final c = _alarm('c', 373);
      final group = _group([a, b, c]);

      final pos = ringPositionFor(group, 'b');

      expect(pos.index1Based, 2);
      expect(pos.total, 3);
      expect(pos.nextAlarm?.id, 'c');
    });

    test('last in chain: correct index and no next alarm', () {
      final a = _alarm('a', 360);
      final b = _alarm('b', 367);
      final c = _alarm('c', 373);
      final group = _group([a, b, c]);

      final pos = ringPositionFor(group, 'c');

      expect(pos.index1Based, 3);
      expect(pos.total, 3);
      expect(pos.nextAlarm, isNull);
    });

    test('unsorted input: sorts by timeMinutes before computing position', () {
      // Alarms provided out of time-order — the helper must sort first.
      final a = _alarm('a', 373); // latest  (06:13)
      final b = _alarm('b', 360); // earliest (06:00)
      final c = _alarm('c', 367); // middle   (06:07)
      // Sorted order: b(360) → c(367) → a(373)
      final group = _group([a, b, c]);

      // 'b' is now index 1; next is 'c'
      final posB = ringPositionFor(group, 'b');
      expect(posB.index1Based, 1);
      expect(posB.total, 3);
      expect(posB.nextAlarm?.id, 'c');

      // 'c' is index 2; next is 'a'
      final posC = ringPositionFor(group, 'c');
      expect(posC.index1Based, 2);
      expect(posC.nextAlarm?.id, 'a');

      // 'a' is last; no next
      final posA = ringPositionFor(group, 'a');
      expect(posA.index1Based, 3);
      expect(posA.nextAlarm, isNull);
    });

    test('ten-alarm chain: first and last boundaries', () {
      final alarms = List.generate(
        10,
        (i) => _alarm('id$i', 360 + i * 7, osAlarmId: i + 1),
      );
      final group = _group(alarms);

      final first = ringPositionFor(group, 'id0');
      expect(first.index1Based, 1);
      expect(first.total, 10);
      expect(first.nextAlarm?.id, 'id1');

      final last = ringPositionFor(group, 'id9');
      expect(last.index1Based, 10);
      expect(last.total, 10);
      expect(last.nextAlarm, isNull);
    });

    test('unknown firingAlarmId throws ArgumentError', () {
      final a = _alarm('a', 360);
      final group = _group([a]);

      expect(
        () => ringPositionFor(group, 'nonexistent'),
        throwsArgumentError,
      );
    });
  });
}
