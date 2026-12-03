import 'package:flutter_test/flutter_test.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/escalation.dart';

void main() {
  AlarmGroup chain({required bool escalate}) {
    final t = DateTime.utc(2024, 1, 1);
    return AlarmGroup(
      id: 'g1',
      name: 'Morning',
      escalate: escalate,
      // Deliberately out of time order: position comes from timeMinutes.
      alarms: const [
        Alarm(id: 'a3', osAlarmId: 3, timeMinutes: 373, order: 2),
        Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0),
        Alarm(id: 'a2', osAlarmId: 2, timeMinutes: 367, order: 1),
        Alarm(
          id: 'off',
          osAlarmId: 4,
          timeMinutes: 380,
          order: 3,
          enabled: false,
        ),
      ],
      createdAt: t,
      updatedAt: t,
    );
  }

  test('escalation ramps volume 0.6 → 1.0 and duration 1× → 2×', () {
    final g = chain(escalate: true);
    final profiles = ['a1', 'a2', 'a3'].map((id) => ringProfileFor(g, id));
    expect(profiles.map((p) => p.volume), [0.6, closeTo(0.8, 1e-9), 1.0]);
    expect(profiles.map((p) => p.ringDuration.inSeconds), [60, 90, 120]);
  });

  test('no escalation keeps the system volume and the group duration', () {
    final g = chain(escalate: false);
    for (final id in ['a1', 'a2', 'a3']) {
      final p = ringProfileFor(g, id);
      expect(p.volume, isNull);
      expect(p.ringDuration, const Duration(seconds: 60));
    }
  });

  test('a single-alarm chain rings at full escalation', () {
    final t = DateTime.utc(2024, 1, 1);
    final g = AlarmGroup(
      id: 'g',
      name: 'n',
      escalate: true,
      alarms: const [Alarm(id: 'a', osAlarmId: 1, timeMinutes: 1, order: 0)],
      createdAt: t,
      updatedAt: t,
    );
    expect(ringProfileFor(g, 'a').volume, 1.0);
  });

  test('an unknown alarm id rings at the start of the ramp', () {
    final p = ringProfileFor(chain(escalate: true), 'missing');
    expect(p.volume, 0.6);
    expect(p.ringDuration, const Duration(seconds: 60));
  });
}
