import 'package:flutter_test/flutter_test.dart';
import 'package:wake/data/config_io.dart';
import 'package:wake/models/alarm_models.dart';

void main() {
  AlarmGroup sampleGroup({String id = 'g1'}) {
    final now = DateTime.utc(2024, 1, 1, 12);
    return AlarmGroup(
      id: id,
      name: 'Weekday wake',
      enabled: true,
      alarms: [
        Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0),
        Alarm(
          id: 'a2',
          osAlarmId: 2,
          timeMinutes: 367,
          order: 1,
          label: 'second',
        ),
      ],
      repeatDays: {Weekday.monday, Weekday.friday},
      dismissMode: DismissMode.wakeProof,
      wakeProofType: WakeProofType.math,
      createdAt: now,
      updatedAt: now,
    );
  }

  group('exportConfig / importConfig', () {
    test('round-trips a list of groups', () {
      final groups = [sampleGroup(id: 'g1'), sampleGroup(id: 'g2')];
      final json = exportConfig(groups, exportedAt: DateTime.utc(2024, 6, 1));
      expect(importConfig(json), groups);
    });

    test('round-trips an empty list', () {
      expect(importConfig(exportConfig([])), isEmpty);
    });

    test('export carries the app / version / exportedAt header', () {
      final json = exportConfig([], exportedAt: DateTime.utc(2024, 6, 1));
      expect(json, contains('"app": "wake"'));
      expect(json, contains('"version": 1'));
      expect(json, contains('2024-06-01'));
    });

    test('rejects invalid JSON', () {
      expect(
        () => importConfig('{not json'),
        throwsA(isA<ConfigImportException>()),
      );
    });

    test('rejects a non-object top level', () {
      expect(
        () => importConfig('[]'),
        throwsA(isA<ConfigImportException>()),
      );
    });

    test('rejects an unsupported (future) version', () {
      expect(
        () => importConfig('{"app":"wake","version":999,"groups":[]}'),
        throwsA(isA<ConfigImportException>()),
      );
    });

    test('rejects a missing groups array', () {
      expect(
        () => importConfig('{"app":"wake","version":1}'),
        throwsA(isA<ConfigImportException>()),
      );
    });

    test('rejects a malformed group entry', () {
      expect(
        () => importConfig('{"app":"wake","version":1,"groups":[{"id":"x"}]}'),
        throwsA(isA<ConfigImportException>()),
      );
    });
  });
}
