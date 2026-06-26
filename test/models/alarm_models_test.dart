import 'package:flutter_test/flutter_test.dart';
import 'package:wake/models/alarm_models.dart';

void main() {
  // ─── Helpers ───────────────────────────────────────────────────────────────

  Alarm makeAlarm({
    String id = 'a1',
    int osAlarmId = 1,
    int timeMinutes = 360, // 06:00
    String? label,
    bool enabled = true,
    int order = 0,
  }) {
    return Alarm(
      id: id,
      osAlarmId: osAlarmId,
      timeMinutes: timeMinutes,
      label: label,
      enabled: enabled,
      order: order,
    );
  }

  AlarmGroup makeGroup({
    String id = 'g1',
    String name = 'Morning',
    bool enabled = false,
    List<Alarm>? alarms,
    Set<Weekday> repeatDays = const {},
    DismissMode dismissMode = DismissMode.tap,
    WakeProofType? wakeProofType,
    bool snoozeEnabled = true,
    Duration snoozeDuration = const Duration(minutes: 5),
    Duration ringDuration = const Duration(seconds: 60),
    Duration volumeFadeIn = const Duration(seconds: 8),
    bool escalate = false,
    String soundId = 'pulse',
    DateTime? skipDate,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    final now = DateTime.utc(2024, 1, 1);
    return AlarmGroup(
      id: id,
      name: name,
      enabled: enabled,
      alarms: alarms ?? [makeAlarm()],
      repeatDays: repeatDays,
      dismissMode: dismissMode,
      wakeProofType: wakeProofType,
      snoozeEnabled: snoozeEnabled,
      snoozeDuration: snoozeDuration,
      ringDuration: ringDuration,
      volumeFadeIn: volumeFadeIn,
      escalate: escalate,
      soundId: soundId,
      skipDate: skipDate,
      createdAt: createdAt ?? now,
      updatedAt: updatedAt ?? now,
    );
  }

  // ─── Alarm tests ───────────────────────────────────────────────────────────

  group('Alarm', () {
    test('hour and minute convenience getters', () {
      final alarm = makeAlarm(timeMinutes: 375); // 06:15
      expect(alarm.hour, 6);
      expect(alarm.minute, 15);
    });

    test('hour and minute at midnight', () {
      final alarm = makeAlarm(timeMinutes: 0);
      expect(alarm.hour, 0);
      expect(alarm.minute, 0);
    });

    test('hour and minute at 23:59', () {
      final alarm = makeAlarm(timeMinutes: 1439);
      expect(alarm.hour, 23);
      expect(alarm.minute, 59);
    });

    test('toJson / fromJson round-trip without label', () {
      final alarm = makeAlarm();
      final json = alarm.toJson();
      final restored = Alarm.fromJson(json);
      expect(restored, alarm);
    });

    test('toJson / fromJson round-trip with label', () {
      final alarm = makeAlarm(label: 'Wake up');
      final json = alarm.toJson();
      final restored = Alarm.fromJson(json);
      expect(restored, alarm);
    });

    test('toJson stores timeMinutes as int', () {
      final alarm = makeAlarm(timeMinutes: 375);
      final json = alarm.toJson();
      expect(json['timeMinutes'], isA<int>());
      expect(json['timeMinutes'], 375);
    });

    test('copyWith changes exactly one field', () {
      final alarm = makeAlarm(timeMinutes: 360, label: 'original');
      final updated = alarm.copyWith(timeMinutes: 420);
      expect(updated.timeMinutes, 420);
      expect(updated.id, alarm.id);
      expect(updated.osAlarmId, alarm.osAlarmId);
      expect(updated.label, alarm.label);
      expect(updated.enabled, alarm.enabled);
      expect(updated.order, alarm.order);
    });

    test('copyWith enabled=false', () {
      final alarm = makeAlarm(enabled: true);
      final updated = alarm.copyWith(enabled: false);
      expect(updated.enabled, false);
      expect(updated.id, alarm.id);
    });

    test('copyWith clearLabel sets label to null; bare null leaves it', () {
      final alarm = makeAlarm(label: 'Wake up');
      expect(alarm.copyWith(clearLabel: true).label, isNull);
      expect(alarm.copyWith().label, 'Wake up');
    });

    test('value equality', () {
      final a1 = makeAlarm(timeMinutes: 360);
      final a2 = makeAlarm(timeMinutes: 360);
      expect(a1, a2);
      expect(a1.hashCode, a2.hashCode);
    });

    test('inequality when fields differ', () {
      final a1 = makeAlarm(timeMinutes: 360);
      final a2 = makeAlarm(timeMinutes: 361);
      expect(a1, isNot(a2));
    });
  });

  // ─── AlarmGroup copyWith clearing ────────────────────────────────────────
  group('AlarmGroup copyWith clearing', () {
    test('clearWakeProofType nulls wakeProofType (wake-proof → tap)', () {
      final g = makeGroup(
        dismissMode: DismissMode.wakeProof,
        wakeProofType: WakeProofType.math,
      );
      final tapped =
          g.copyWith(dismissMode: DismissMode.tap, clearWakeProofType: true);
      expect(tapped.dismissMode, DismissMode.tap);
      expect(tapped.wakeProofType, isNull);
      // a bare null leaves it unchanged
      expect(g.copyWith().wakeProofType, WakeProofType.math);
    });

    test('clearSkipDate nulls skipDate (skip consumed per spec §4)', () {
      final g = makeGroup(skipDate: DateTime.utc(2024, 6, 1));
      expect(g.copyWith(clearSkipDate: true).skipDate, isNull);
      expect(g.copyWith().skipDate, DateTime.utc(2024, 6, 1));
    });
  });

  // ─── Weekday / DismissMode / WakeProofType round-trips ────────────────────

  group('Enum serialization', () {
    test('Weekday name round-trips for all values', () {
      for (final day in Weekday.values) {
        expect(Weekday.values.byName(day.name), day);
      }
    });

    test('DismissMode name round-trips', () {
      for (final mode in DismissMode.values) {
        expect(DismissMode.values.byName(mode.name), mode);
      }
    });

    test('WakeProofType name round-trips', () {
      for (final type in WakeProofType.values) {
        expect(WakeProofType.values.byName(type.name), type);
      }
    });
  });

  // ─── AlarmGroup tests ──────────────────────────────────────────────────────

  group('AlarmGroup', () {
    test('toJson / fromJson round-trip — minimal (no repeatDays, no nullable)', () {
      final group = makeGroup();
      final json = group.toJson();
      final restored = AlarmGroup.fromJson(json);
      expect(restored, group);
    });

    test('toJson / fromJson with repeatDays', () {
      final group = makeGroup(
        repeatDays: {Weekday.monday, Weekday.friday},
      );
      final json = group.toJson();
      final restored = AlarmGroup.fromJson(json);
      expect(restored.repeatDays, {Weekday.monday, Weekday.friday});
      expect(restored, group);
    });

    test('repeatDays is stored as sorted list of names', () {
      final group = makeGroup(
        repeatDays: {Weekday.wednesday, Weekday.monday},
      );
      final json = group.toJson();
      expect(json['repeatDays'], isList);
      final list = json['repeatDays'] as List<dynamic>;
      // sorted: monday before wednesday
      expect(list, ['monday', 'wednesday']);
    });

    test('toJson / fromJson with wakeProofType', () {
      final group = makeGroup(
        dismissMode: DismissMode.wakeProof,
        wakeProofType: WakeProofType.math,
      );
      final json = group.toJson();
      final restored = AlarmGroup.fromJson(json);
      expect(restored.dismissMode, DismissMode.wakeProof);
      expect(restored.wakeProofType, WakeProofType.math);
      expect(restored, group);
    });

    test('toJson / fromJson null wakeProofType survives round-trip', () {
      final group = makeGroup(wakeProofType: null);
      final json = group.toJson();
      final restored = AlarmGroup.fromJson(json);
      expect(restored.wakeProofType, isNull);
    });

    test('toJson / fromJson with skipDate', () {
      final skip = DateTime.utc(2024, 3, 15);
      final group = makeGroup(skipDate: skip);
      final json = group.toJson();
      final restored = AlarmGroup.fromJson(json);
      expect(restored.skipDate, skip);
    });

    test('toJson / fromJson null skipDate survives round-trip', () {
      final group = makeGroup(skipDate: null);
      final json = group.toJson();
      final restored = AlarmGroup.fromJson(json);
      expect(restored.skipDate, isNull);
    });

    test('Duration serialized as whole seconds', () {
      final group = makeGroup(
        snoozeDuration: const Duration(minutes: 5),
        ringDuration: const Duration(seconds: 60),
        volumeFadeIn: const Duration(seconds: 8),
      );
      final json = group.toJson();
      expect(json['snoozeDuration'], 300); // 5*60
      expect(json['ringDuration'], 60);
      expect(json['volumeFadeIn'], 8);
    });

    test('DateTime serialized as UTC ISO-8601', () {
      final group = makeGroup(
        createdAt: DateTime.utc(2024, 1, 1, 8, 0, 0),
      );
      final json = group.toJson();
      expect(json['createdAt'], '2024-01-01T08:00:00.000Z');
    });

    test('fromJson applies defaults when optional keys absent', () {
      // Start from a minimal JSON, remove optional keys
      final group = makeGroup();
      final json = group.toJson()
        ..remove('snoozeEnabled')
        ..remove('snoozeDuration')
        ..remove('ringDuration')
        ..remove('volumeFadeIn')
        ..remove('escalate')
        ..remove('soundId')
        ..remove('skipDate')
        ..remove('wakeProofType');
      final restored = AlarmGroup.fromJson(json);
      expect(restored.snoozeEnabled, true);
      expect(restored.snoozeDuration, const Duration(minutes: 5));
      expect(restored.ringDuration, const Duration(seconds: 60));
      expect(restored.volumeFadeIn, const Duration(seconds: 8));
      expect(restored.escalate, false);
      expect(restored.soundId, 'pulse');
      expect(restored.skipDate, isNull);
      expect(restored.wakeProofType, isNull);
    });

    test('multi-alarm chain round-trip', () {
      final alarms = [
        makeAlarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0),
        makeAlarm(id: 'a2', osAlarmId: 2, timeMinutes: 367, order: 1),
        makeAlarm(id: 'a3', osAlarmId: 3, timeMinutes: 373, order: 2),
      ];
      final group = makeGroup(alarms: alarms);
      final json = group.toJson();
      final restored = AlarmGroup.fromJson(json);
      expect(restored.alarms.length, 3);
      expect(restored.alarms[0].timeMinutes, 360);
      expect(restored.alarms[1].timeMinutes, 367);
      expect(restored.alarms[2].timeMinutes, 373);
      expect(restored, group);
    });

    test('copyWith changes exactly one field and preserves rest', () {
      final group = makeGroup(name: 'original', enabled: false);
      final updated = group.copyWith(name: 'updated');
      expect(updated.name, 'updated');
      expect(updated.id, group.id);
      expect(updated.enabled, group.enabled);
      expect(updated.alarms, group.alarms);
      expect(updated.repeatDays, group.repeatDays);
      expect(updated.dismissMode, group.dismissMode);
      expect(updated.snoozeEnabled, group.snoozeEnabled);
      expect(updated.snoozeDuration, group.snoozeDuration);
      expect(updated.ringDuration, group.ringDuration);
      expect(updated.soundId, group.soundId);
      expect(updated.createdAt, group.createdAt);
    });

    test('copyWith enabled=true', () {
      final group = makeGroup(enabled: false);
      final armed = group.copyWith(enabled: true);
      expect(armed.enabled, true);
      expect(armed.name, group.name);
    });

    test('value equality', () {
      final g1 = makeGroup();
      final g2 = makeGroup();
      expect(g1, g2);
      expect(g1.hashCode, g2.hashCode);
    });

    test('inequality when field differs', () {
      final g1 = makeGroup(name: 'A');
      final g2 = makeGroup(name: 'B');
      expect(g1, isNot(g2));
    });

    test('empty repeatDays round-trip', () {
      final group = makeGroup(repeatDays: const {});
      final json = group.toJson();
      final restored = AlarmGroup.fromJson(json);
      expect(restored.repeatDays, isEmpty);
    });

    test('all Weekday values in repeatDays round-trip', () {
      final group = makeGroup(repeatDays: Weekday.values.toSet());
      final restored = AlarmGroup.fromJson(group.toJson());
      expect(restored.repeatDays, Weekday.values.toSet());
    });
  });
}
