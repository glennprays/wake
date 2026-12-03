/// Bridges "OS alarm X is ringing" to the ringing session, and keeps the OS
/// schedule reconciled.
///
/// Read once from the app root. It:
/// 1. reconciles on start (cold start, boot, app update);
/// 2. reconciles on every system event (time / zone / permission change);
/// 3. on every change of the ringing set: reconciles (a ring started or ended
///    — recurrence rollover and one-shot auto-disarm), drops a session whose
///    alarm was stopped outside the app, and presents the newest ringing alarm.
///    The newest nag takes over: an older one still sounding is stopped, so
///    only one sound plays at a time.
library;

import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:wake/services/alarm_scheduler.dart';
import 'package:wake/state/alarm_repository_provider.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/state/group_list_provider.dart';
import 'package:wake/state/ringing_controller.dart';
import 'package:wake/state/system_events_provider.dart';

part 'ring_coordinator.g.dart';

@Riverpod(keepAlive: true)
Future<void> ringCoordinator(Ref ref) async {
  final scheduler = await ref.watch(alarmSchedulerProvider.future);
  final repo = await ref.watch(alarmRepositoryProvider.future);
  final groups = ref.read(groupListProvider.notifier);

  await groups.reconcile();

  final events = ref.watch(systemEventSourceProvider)().listen((_) {
    unawaited(groups.reconcile());
  });
  ref.onDispose(events.cancel);

  var lastIds = <int>{};
  final presented = <int>{};

  Future<void> onRinging(List<RingingAlarm> list) async {
    final ids = {for (final r in list) r.osAlarmId};
    if (ids.length != lastIds.length || !ids.containsAll(lastIds)) {
      unawaited(groups.reconcile());
    }
    lastIds = ids;
    presented.retainAll(ids);

    final controller = ref.read(ringingControllerProvider.notifier);
    final current = ref.read(ringingControllerProvider);
    if (current != null &&
        current.isActive &&
        !ids.contains(current.ringingOsAlarmId)) {
      controller.dismissedExternally();
    }

    RingingAlarm? top;
    for (final r in list) {
      if (top == null ||
          r.firedAt.isAfter(top.firedAt) ||
          (r.firedAt.isAtSameMomentAs(top.firedAt) &&
              r.osAlarmId > top.osAlarmId)) {
        top = r;
      }
    }
    if (top == null || presented.contains(top.osAlarmId)) return;
    presented.add(top.osAlarmId);

    final group = repo.getById(top.groupId);
    if (group == null || !group.alarms.any((a) => a.id == top!.alarmId)) {
      await scheduler.stop(top.osAlarmId);
      return;
    }

    // One sound at a time: every other ringing alarm stops, including ones
    // that arrived in the same update (an OEM freezer can release several
    // held nags at once).
    for (final other in list) {
      if (other.osAlarmId != top.osAlarmId) {
        presented.add(other.osAlarmId);
        await scheduler.stop(other.osAlarmId);
      }
    }
    controller.present(
      group: group,
      firingAlarmId: top.alarmId,
      osAlarmId: top.osAlarmId,
      isTest: top.isTest,
    );
  }

  // Serialize handling so a burst of changes is processed in order.
  var chain = Future<void>.value();
  final ringing = scheduler.watchRinging().listen((list) {
    chain = chain
        .then((_) => onRinging(list))
        // Report, but keep later changes flowing.
        .catchError(Zone.current.handleUncaughtError);
  });
  ref.onDispose(ringing.cancel);
}
