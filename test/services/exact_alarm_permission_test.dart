import 'package:flutter_test/flutter_test.dart';
import 'package:wake/services/exact_alarm_permission.dart';

/// A fake [ExactAlarmGate] that returns a fixed grant state and records whether
/// the settings page was opened.
class _FakeGate implements ExactAlarmGate {
  _FakeGate(this.granted);

  bool granted;
  int openSettingsCalls = 0;

  @override
  Future<bool> canScheduleExactAlarms() async => granted;

  @override
  Future<void> openSettings() async => openSettingsCalls++;
}

void main() {
  group('requireExactAlarmPermission', () {
    test('does not throw when the capability is granted', () async {
      await expectLater(
        requireExactAlarmPermission(_FakeGate(true)),
        completes,
      );
    });

    test('throws ExactAlarmPermissionException when the capability is off',
        () async {
      await expectLater(
        requireExactAlarmPermission(_FakeGate(false)),
        throwsA(isA<ExactAlarmPermissionException>()),
      );
    });
  });

  group('ExactAlarmPermissionException', () {
    test('message points at the Alarms & reminders fix', () {
      const ex = ExactAlarmPermissionException();
      expect(ex.message, contains('Alarms & reminders'));
      expect(ex.message, contains('arm again'));
    });

    test('voice: no exclamation marks', () {
      const ex = ExactAlarmPermissionException();
      expect(ex.message.contains('!'), isFalse);
    });

    test('toString carries the message', () {
      const ex = ExactAlarmPermissionException();
      expect(ex.toString(), contains(ex.message));
    });
  });
}
