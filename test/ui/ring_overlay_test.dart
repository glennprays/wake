/// End-to-end ring bridge through the real app root: a ringing OS alarm shows
/// the Dawn screen over Home, and STOP removes it.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:wake/main.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/alarm_scheduler.dart';
import 'package:wake/services/fake_alarm_scheduler.dart';
import 'package:wake/state/alarm_repository_provider.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/state/clock_provider.dart';
import 'package:wake/state/timer_factory_provider.dart';

import '../support/fake_timer_factory.dart';
import '../support/in_memory_alarm_repository.dart';

void main() {
  setUpAll(tzdata.initializeTimeZones);

  testWidgets('a ring overlays the Dawn screen; STOP returns to Home',
      (tester) async {
    final repo = InMemoryAlarmRepository();
    await repo.setOnboarded();
    final t = DateTime.utc(2026, 1, 1);
    await repo.upsert(
      AlarmGroup(
        id: 'g1',
        name: 'Weekday wake',
        enabled: true,
        repeatDays: const {Weekday.thursday},
        alarms: const [
          Alarm(id: 'a1', osAlarmId: 1, timeMinutes: 360, order: 0),
        ],
        createdAt: t,
        updatedAt: t,
      ),
    );
    final scheduler = FakeAlarmScheduler();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          alarmRepositoryProvider.overrideWith((ref) async => repo),
          alarmSchedulerProvider.overrideWith((ref) => scheduler),
          timerFactoryProvider.overrideWith((ref) => FakeTimerFactory().call),
          clockProvider.overrideWith(
            (ref) => () => DateTime.utc(2026, 1, 15, 6),
          ),
          timezoneLocationProvider.overrideWith(
            (ref) => () => tz.getLocation('Etc/UTC'),
          ),
        ],
        child: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: const WakeApp(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('WAKE'), findsOneWidget);

    scheduler.emitRinging([
      RingingAlarm(
        osAlarmId: 1,
        groupId: 'g1',
        alarmId: 'a1',
        firedAt: DateTime.utc(2026, 1, 15, 6),
        isSnooze: false,
        isTest: false,
      ),
    ]);
    await tester.pump();
    await tester.pump();
    expect(find.text('STOP'), findsOneWidget);

    await tester.tap(find.text('STOP'));
    await tester.pump();
    await tester.pump();
    expect(find.text('STOP'), findsNothing);
    expect(find.text('WAKE'), findsOneWidget);
    expect(scheduler.stopCalls, [1]);
  });
}
