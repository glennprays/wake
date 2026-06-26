import 'package:flutter_test/flutter_test.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/alarm_settings_mapper.dart';
import 'package:wake/services/scheduling_planner.dart';

void main() {
  AlarmGroup makeGroup({
    String id = 'g1',
    String name = 'Morning',
    String soundId = 'pulse',
    Duration volumeFadeIn = const Duration(seconds: 8),
  }) {
    final t = DateTime.utc(2024, 1, 1);
    return AlarmGroup(
      id: id,
      name: name,
      soundId: soundId,
      volumeFadeIn: volumeFadeIn,
      alarms: const [Alarm(id: 'a1', osAlarmId: 7, timeMinutes: 360, order: 0)],
      createdAt: t,
      updatedAt: t,
    );
  }

  ScheduledAlarm scheduled({
    int osAlarmId = 7,
    DateTime? fireAtUtc,
  }) =>
      ScheduledAlarm(
        osAlarmId: osAlarmId,
        fireAtUtc: fireAtUtc ?? DateTime.utc(2024, 6, 1, 13, 0),
        groupId: 'g1',
        alarmId: 'a1',
      );

  group('toAlarmSettings', () {
    test('id is the chain step osAlarmId', () {
      final s = toAlarmSettings(scheduled(osAlarmId: 7), makeGroup());
      expect(s.id, 7);
    });

    test('dateTime preserves the exact fire instant', () {
      final fire = DateTime.utc(2024, 6, 1, 13, 0);
      final s = toAlarmSettings(scheduled(fireAtUtc: fire), makeGroup());
      expect(s.dateTime.isAtSameMomentAs(fire), isTrue);
    });

    test('reliability flags are set', () {
      final s = toAlarmSettings(scheduled(), makeGroup());
      expect(s.androidFullScreenIntent, isTrue);
      expect(s.vibrate, isTrue);
      expect(s.loopAudio, isTrue);
      expect(s.warningNotificationOnKill, isTrue);
    });

    test('swipe-away must not silence a ringing alarm', () {
      final s = toAlarmSettings(scheduled(), makeGroup());
      expect(s.androidStopAlarmOnTermination, isFalse);
    });

    test('fade volume when the group fades in', () {
      final s = toAlarmSettings(
        scheduled(),
        makeGroup(volumeFadeIn: const Duration(seconds: 8)),
      );
      expect(s.volumeSettings.fadeDuration, const Duration(seconds: 8));
    });

    test('fixed volume (no fade) when fade-in is zero', () {
      final s = toAlarmSettings(
        scheduled(),
        makeGroup(volumeFadeIn: Duration.zero),
      );
      expect(s.volumeSettings.fadeDuration, isNull);
    });

    test('notification carries the group name and a stop action', () {
      final s = toAlarmSettings(scheduled(), makeGroup(name: 'Gym'));
      expect(s.notificationSettings.title, 'Gym');
      expect(s.notificationSettings.stopButton, 'Stop');
      expect(s.notificationSettings.body, isNotEmpty);
      // Voice: no exclamation marks.
      expect(s.notificationSettings.body.contains('!'), isFalse);
    });

    test('payload carries the group id for the ring handler', () {
      final s = toAlarmSettings(scheduled(), makeGroup(id: 'gX'));
      expect(s.payload, 'gX');
    });

    test('default soundId falls back to the device alarm sound (null asset)',
        () {
      final s = toAlarmSettings(scheduled(), makeGroup(soundId: 'pulse'));
      expect(s.assetAudioPath, isNull);
    });
  });

  group('resolveSoundAsset', () {
    test('not-yet-bundled / default ids resolve to null (device default)', () {
      expect(resolveSoundAsset('pulse'), isNull);
      expect(resolveSoundAsset('anything'), isNull);
    });
  });

  group('snoozeIdFor', () {
    test('maps the smallest osAlarmId to -2 (never 0 or -1)', () {
      expect(snoozeIdFor(1), -2);
    });

    test('maps the largest osAlarmId to int-min (within the allowed range)',
        () {
      expect(snoozeIdFor(0x7FFFFFFF), -2147483648);
    });

    test('is injective and always in the negative space', () {
      final seen = <int>{};
      for (final os in [1, 2, 3, 100, 0x7FFFFFFF]) {
        final id = snoozeIdFor(os);
        expect(id, lessThanOrEqualTo(-2));
        expect(seen.add(id), isTrue, reason: 'collision at $os');
      }
    });

    test('round-trips back to the chain osAlarmId', () {
      for (final os in [1, 2, 42, 0x7FFFFFFF]) {
        expect(osAlarmIdFromSnoozeId(snoozeIdFor(os)), os);
      }
    });
  });

  group('toSnoozeAlarmSettings', () {
    const alarm = Alarm(id: 'a1', osAlarmId: 7, timeMinutes: 360, order: 0);

    test('uses the negative snooze id, not the chain id', () {
      final fireAt = DateTime.utc(2024, 6, 1, 13, 5);
      final s = toSnoozeAlarmSettings(alarm, makeGroup(), fireAt: fireAt);
      expect(s.id, snoozeIdFor(7));
      expect(s.id, isNot(7));
    });

    test('fires at the requested instant and inherits ring behavior', () {
      final fireAt = DateTime.utc(2024, 6, 1, 13, 5);
      final s = toSnoozeAlarmSettings(alarm, makeGroup(), fireAt: fireAt);
      expect(s.dateTime.isAtSameMomentAs(fireAt), isTrue);
      expect(s.androidFullScreenIntent, isTrue);
      expect(s.vibrate, isTrue);
    });
  });
}
