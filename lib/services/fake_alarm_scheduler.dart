/// A recording [AlarmScheduler] for host tests.
///
/// Records every call so state controllers and UI (Phase 3+) can be unit-tested
/// without the OS layer. Pure Dart — no Flutter, no platform channels.
library;

import 'dart:async';

import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/alarm_scheduler.dart';

/// A single recorded `snooze` invocation.
typedef SnoozeCall = ({Alarm alarm, AlarmGroup group, Duration duration});

/// An in-memory [AlarmScheduler] that records calls instead of touching the OS.
///
/// Beyond the raw call logs it tracks a simple armed/disarmed view via
/// [armedGroupIds] so tests can assert "is this group currently armed?" the way
/// the real scheduler's persistence would.
class FakeAlarmScheduler implements AlarmScheduler {
  /// Groups passed to [arm], in call order.
  final List<AlarmGroup> armCalls = [];

  /// Groups passed to [disarm], in call order.
  final List<AlarmGroup> disarmCalls = [];

  /// Each [reconcile] invocation's argument list, in call order.
  final List<List<AlarmGroup>> reconcileCalls = [];

  /// What the next [reconcile] calls return (consumed one-shot group ids).
  Set<String> consumedToReturn = {};

  /// Groups passed to [test], in call order.
  final List<AlarmGroup> testCalls = [];

  /// When set, [arm] records the call and then throws this.
  Exception? armError;

  final StreamController<List<RingingAlarm>> _ringing =
      StreamController<List<RingingAlarm>>.broadcast();

  /// Pushes a new ringing set to [watchRinging] listeners.
  void emitRinging(List<RingingAlarm> alarms) => _ringing.add(alarms);

  /// `osAlarmId`s passed to [stop] (single-alarm silence), in call order.
  final List<int> stopCalls = [];

  /// Recorded [snooze] invocations, in call order.
  final List<SnoozeCall> snoozeCalls = [];

  /// Groups passed to [stopAllRemaining], in call order.
  final List<AlarmGroup> stopAllRemainingCalls = [];

  final Set<String> _armedGroupIds = {};

  /// Ids of groups currently considered armed (a disabled group never arms).
  Set<String> get armedGroupIds => Set.unmodifiable(_armedGroupIds);

  /// Whether [groupId] is currently armed.
  bool isArmed(String groupId) => _armedGroupIds.contains(groupId);

  @override
  Future<void> arm(AlarmGroup group) async {
    armCalls.add(group);
    final error = armError;
    if (error != null) throw error;
    if (group.enabled) {
      _armedGroupIds.add(group.id);
    }
  }

  @override
  Future<void> disarm(AlarmGroup group) async {
    disarmCalls.add(group);
    _armedGroupIds.remove(group.id);
  }

  @override
  Future<Set<String>> reconcile(List<AlarmGroup> groups) async {
    reconcileCalls.add(List.unmodifiable(groups));
    for (final group in groups) {
      if (group.enabled) {
        _armedGroupIds.add(group.id);
      } else {
        _armedGroupIds.remove(group.id);
      }
    }
    return consumedToReturn;
  }

  @override
  Stream<List<RingingAlarm>> watchRinging() => _ringing.stream;

  @override
  Future<void> test(AlarmGroup group) async {
    testCalls.add(group);
  }

  @override
  Future<void> stop(int osAlarmId) async {
    stopCalls.add(osAlarmId);
  }

  @override
  Future<void> snooze({
    required Alarm alarm,
    required AlarmGroup group,
    required Duration duration,
  }) async {
    snoozeCalls.add((alarm: alarm, group: group, duration: duration));
  }

  @override
  Future<void> stopAllRemaining(AlarmGroup group) async {
    stopAllRemainingCalls.add(group);
    // The group stays armed for future recurrence; only the current
    // occurrence's pending alarms are cleared. Armed state is unchanged.
  }

  /// Clears all recorded calls and armed state.
  void reset() {
    armCalls.clear();
    disarmCalls.clear();
    reconcileCalls.clear();
    testCalls.clear();
    stopCalls.clear();
    snoozeCalls.clear();
    stopAllRemainingCalls.clear();
    _armedGroupIds.clear();
  }
}
