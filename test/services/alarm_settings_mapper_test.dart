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

  ScheduledAlarm scheduled({int osAlarmId = 7, DateTime? fireAtUtc}) =>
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
      expect(s.notificationSettings.icon, 'ic_stat_wake');
      expect(s.notificationSettings.body, isNotEmpty);
      // Voice: no exclamation marks.
      expect(s.notificationSettings.body.contains('!'), isFalse);
    });

    test('payload round-trips group and alarm ids', () {
      final s = toAlarmSettings(scheduled(), makeGroup(id: 'g1'));
      expect(decodeRingPayload(s.payload), (
        groupId: 'g1',
        alarmId: 'a1',
        isTest: false,
      ));
    });

    test('undecodable payloads are null', () {
      expect(decodeRingPayload('g1'), isNull);
      expect(decodeRingPayload(null), isNull);
      expect(decodeRingPayload('{"g":"g1"}'), isNull);
    });

    test('sound id maps to the plugin audio path', () {
      String? path(String id) =>
          toAlarmSettings(scheduled(), makeGroup(soundId: id)).assetAudioPath;
      expect(path('pulse'), 'assets/sounds/pulse.mp3');
      expect(path('system_default'), isNull);
      expect(path('system_cesium'), isNull);
      expect(path('file:rain.mp3'), 'sounds/rain.mp3');
    });

    test('overlapping and same-second nags are kept, via setAlarmClock', () {
      final s = toAlarmSettings(scheduled(), makeGroup());
      expect(s.allowAlarmOverlap, isTrue);
      expect(s.allowSameSecondScheduling, isTrue);
      expect(s.androidAlarmClock, isTrue);
    });

    test('wake-proof groups cannot be stopped from the notification', () {
      final s = toAlarmSettings(
        scheduled(),
        makeGroup().copyWith(
          dismissMode: DismissMode.wakeProof,
          wakeProofType: WakeProofType.math,
        ),
      );
      expect(s.notificationSettings.stopButton, isNull);
      expect(s.notificationSettings.androidStopAlarmOnDismiss, isFalse);
      final tap = toAlarmSettings(scheduled(), makeGroup());
      expect(tap.notificationSettings.stopButton, 'Stop');
      expect(tap.notificationSettings.androidStopAlarmOnDismiss, isTrue);
    });

    test('escalation ramps volume across the chain', () {
      final t = DateTime.utc(2024, 1, 1);
      AlarmGroup chain(bool escalate) => AlarmGroup(
        id: 'g1',
        name: 'Morning',
        escalate: escalate,
        volumeFadeIn: Duration.zero,
        alarms: const [
          Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0),
          Alarm(id: 'a2', osAlarmId: 2, timeMinutes: 367, order: 1),
          Alarm(id: 'a3', osAlarmId: 3, timeMinutes: 373, order: 2),
        ],
        createdAt: t,
        updatedAt: t,
      );
      double? volumeOf(AlarmGroup g, String alarmId) => toAlarmSettings(
        ScheduledAlarm(
          osAlarmId: 1,
          fireAtUtc: DateTime.utc(2024, 6, 1),
          groupId: 'g1',
          alarmId: alarmId,
        ),
        g,
      ).volumeSettings.volume;
      expect(['a1', 'a2', 'a3'].map((a) => volumeOf(chain(true), a)), [
        0.6,
        closeTo(0.8, 1e-9),
        1.0,
      ]);
      expect(volumeOf(chain(false), 'a3'), isNull);
    });
  });

  group('alarm names', () {
    test('a named alarm puts its name in the notification body', () {
      final t = DateTime.utc(2024, 1, 1);
      final g = AlarmGroup(
        id: 'g1',
        name: 'Morning',
        alarms: const [
          Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0, label: 'Shower'),
          Alarm(id: 'a2', osAlarmId: 2, timeMinutes: 367, order: 1),
        ],
        createdAt: t,
        updatedAt: t,
      );
      ScheduledAlarm at(String id) => ScheduledAlarm(
            osAlarmId: 1,
            fireAtUtc: DateTime.utc(2024, 6, 1),
            groupId: 'g1',
            alarmId: id,
          );
      expect(toAlarmSettings(at('a1'), g).notificationSettings.body, 'Shower');
      expect(toAlarmSettings(at('a2'), g).notificationSettings.body,
          'Time to get up');
    });
  });

  group('toTestAlarmSettings', () {
    test('uses the reserved test id and a test payload', () {
      final fireAt = DateTime.utc(2024, 6, 1, 13, 0, 2);
      final s = toTestAlarmSettings(makeGroup(), fireAt: fireAt);
      expect(s.id, 0x7FFFFFFF);
      expect(s.id, testOsAlarmId);
      expect(s.dateTime.isAtSameMomentAs(fireAt), isTrue);
      expect(decodeRingPayload(s.payload), (
        groupId: 'g1',
        alarmId: 'a1',
        isTest: true,
      ));
    });
  });

  group('snoozeIdFor', () {
    test('maps the smallest osAlarmId to -2 (never 0 or -1)', () {
      expect(snoozeIdFor(1), -2);
    });

    test(
      'maps the largest osAlarmId to int-min (within the allowed range)',
      () {
        expect(snoozeIdFor(0x7FFFFFFF), -2147483648);
      },
    );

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
