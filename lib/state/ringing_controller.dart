/// Ringing-session controller — the runtime state behind the Dawn ringing
/// screen.
///
/// Holds a nullable [RingingSession]; null means nothing is ringing. Inject
/// via [ringingControllerProvider]. No Flutter, no OS imports — fully
/// host-testable.
///
/// ## Lifecycle
/// 1. Native alarm fires → `ringCoordinatorProvider` calls [present] with the
///    group, the alarm id and the OS alarm actually sounding.
/// 2. Controller computes [RingPosition], sets [state], and starts the
///    auto-silence timer.
/// 3. User action:
///    - [stop] — silence THIS alarm; session ends; chain untouched.
///    - [snooze] — re-fire once at `now + snoozeDuration`; chain keeps running;
///      session stays active with [RingingSession.snoozed] = true.
///    - [stopAllRemaining] — "I'm up"; cancels today's chain; session ends.
/// 4. If ignored: after the nag's ring duration ([ringProfileFor]) the
///    auto-silence timer fires, marks [RingingSession.missed] = true (for wake
///    stats) and silences the OS alarm. The chain is NOT cancelled (next alarm
///    fires on its own schedule).
/// 5. Stopped outside the app (notification Stop / swipe):
///    [dismissedExternally] clears the session.
library;

import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/escalation.dart';
import 'package:wake/services/ring_position.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/state/clock_provider.dart';
import 'package:wake/state/group_list_provider.dart';
import 'package:wake/state/timer_factory_provider.dart';

part 'ringing_controller.g.dart';

// ─── RingingSession ───────────────────────────────────────────────────────────

/// Immutable snapshot of an active (or just-silenced) ringing alarm.
///
/// Null [RingingController] state means nothing is ringing.
class RingingSession {
  const RingingSession({
    required this.group,
    required this.alarm,
    required this.position,
    required this.startedAt,
    required this.ringingOsAlarmId,
    this.isTest = false,
    this.snoozed = false,
    this.missed = false,
  });

  /// The alarm group that triggered this session.
  final AlarmGroup group;

  /// The specific alarm currently ringing.
  final Alarm alarm;

  /// Chain position for the "alarm N of M · next HH:MM" UI copy.
  final RingPosition position;

  /// Wall-clock time when [RingingController.present] was called (UTC).
  /// Supplied by [clockProvider]; deterministic in tests.
  final DateTime startedAt;

  /// The OS alarm actually sounding: the chain id, a snooze id or the test id.
  final int ringingOsAlarmId;

  /// A "test this group now" ring: snooze and stop-all act as stop.
  final bool isTest;

  /// True after [RingingController.snooze] — the chain keeps running.
  final bool snoozed;

  /// True after the auto-silence timer fires — alarm was ignored.
  /// The chain is NOT cancelled; this is information for wake stats.
  final bool missed;

  /// Still ringing and awaiting the user (neither snoozed nor missed).
  bool get isActive => !snoozed && !missed;

  RingingSession copyWith({
    AlarmGroup? group,
    Alarm? alarm,
    RingPosition? position,
    DateTime? startedAt,
    bool? snoozed,
    bool? missed,
  }) {
    return RingingSession(
      group: group ?? this.group,
      alarm: alarm ?? this.alarm,
      position: position ?? this.position,
      startedAt: startedAt ?? this.startedAt,
      ringingOsAlarmId: ringingOsAlarmId,
      isTest: isTest,
      snoozed: snoozed ?? this.snoozed,
      missed: missed ?? this.missed,
    );
  }

  @override
  String toString() =>
      'RingingSession(alarm: ${alarm.id}, os: $ringingOsAlarmId, '
      'position: $position, test: $isTest, snoozed: $snoozed, '
      'missed: $missed)';
}

// ─── RingingController ────────────────────────────────────────────────────────

/// Riverpod [Notifier] backing the Dawn ringing screen.
///
/// State is [RingingSession?] — null when nothing is ringing.
/// Kept alive so the session survives navigation rebuilds during ringing.
@Riverpod(keepAlive: true)
class RingingController extends _$RingingController {
  Timer? _silenceTimer;

  /// Set while a stop / snooze / stop-all is in flight, so a double tap (or a
  /// challenge completing twice) acts once.
  bool _busy = false;

  @override
  RingingSession? build() => null;

  // ─── Actions ────────────────────────────────────────────────────────────────

  /// Starts a ringing session for [firingAlarmId] within [group].
  ///
  /// [osAlarmId] is the OS alarm sounding (defaults to the chain alarm's id;
  /// differs for a snooze re-fire or a test ring). Cancels any previous
  /// session's auto-silence timer, computes the chain position, stamps
  /// [RingingSession.startedAt] from [clockProvider], and starts the nag's
  /// auto-silence timer ([ringProfileFor] — longer for escalated nags).
  ///
  /// Throws [ArgumentError] if [firingAlarmId] is not in [group].
  void present({
    required AlarmGroup group,
    required String firingAlarmId,
    int? osAlarmId,
    bool isTest = false,
  }) {
    _cancelTimer();

    final alarm = group.alarms.firstWhere(
      (a) => a.id == firingAlarmId,
      orElse: () => throw ArgumentError.value(
        firingAlarmId,
        'firingAlarmId',
        'Alarm "$firingAlarmId" not found in group "${group.id}".',
      ),
    );

    final position = ringPositionFor(group, firingAlarmId);
    // startedAt is stored in UTC; the canonical clock is local, so convert.
    final now = ref.read(clockProvider)().toUtc();

    state = RingingSession(
      group: group,
      alarm: alarm,
      position: position,
      startedAt: now,
      ringingOsAlarmId: osAlarmId ?? alarm.osAlarmId,
      isTest: isTest,
    );

    final factory = ref.read(timerFactoryProvider);
    _silenceTimer = factory(
      ringProfileFor(group, firingAlarmId).ringDuration,
      _onAutoSilence,
    );
  }

  /// Silences this alarm only. Session ends; chain is untouched.
  ///
  /// Build-spec §4 "Stop (single)" — independent dismiss is the default.
  /// Silences the currently-ringing OS alarm through the scheduler before
  /// clearing state — the `alarm` plugin keeps the foreground-service audio
  /// playing until the alarm is explicitly stopped.
  Future<void> stop() => _once(() async {
        final session = state;
        if (session != null) await _stopNow(session);
      });

  /// Re-fires the current alarm once at `now + group.snoozeDuration`.
  ///
  /// The chain keeps running underneath. [RingingSession.snoozed] is set to
  /// true so the UI can show a "snoozed" chip.
  Future<void> snooze() => _once(_snooze);

  Future<void> _snooze() async {
    final session = state;
    if (session == null) return;
    if (session.isTest) return _stopNow(session);

    // The alarm is handled (snoozed), not ignored — cancel the auto-silence
    // timer so it can't later mark this session `missed`.
    _cancelTimer();
    final scheduler = await ref.read(alarmSchedulerProvider.future);
    // Silence the ringing OS alarm before scheduling the re-fire, otherwise
    // the foreground-service audio keeps playing under the snooze.
    await scheduler.stop(session.ringingOsAlarmId);
    await scheduler.snooze(
      alarm: session.alarm,
      group: session.group,
      duration: session.group.snoozeDuration,
    );
    state = session.copyWith(snoozed: true);
  }

  /// "I'm up" — cancels all of this group's alarms still pending today.
  ///
  /// Session ends. A repeating group skips the rest of today and stays armed;
  /// a one-shot group is disarmed ([GroupList.stopRemaining]). Build-spec §4
  /// "Stop all remaining".
  Future<void> stopAllRemaining() => _once(_stopAllRemaining);

  Future<void> _stopAllRemaining() async {
    final session = state;
    if (session == null) return;
    if (session.isTest) return _stopNow(session);

    _cancelTimer();
    await ref.read(groupListProvider.notifier).stopRemaining(session.group);
    state = null;
  }

  /// The ringing OS alarm was stopped outside the app (notification Stop or
  /// swipe): drop the session without touching the scheduler.
  void dismissedExternally() {
    _cancelTimer();
    state = null;
  }

  // ─── Private ────────────────────────────────────────────────────────────────

  /// Called when the ring-duration timer fires with no user action.
  ///
  /// Marks [RingingSession.missed] = true (build-spec §4 "Ignored") and
  /// silences the OS alarm (it loops until stopped). Does NOT cancel the chain
  /// — the next alarm fires on its own schedule.
  void _onAutoSilence() {
    final session = state;
    if (session == null) return;
    state = session.copyWith(missed: true);
    unawaited(_silence(session.ringingOsAlarmId));
  }

  Future<void> _silence(int osAlarmId) async {
    final scheduler = await ref.read(alarmSchedulerProvider.future);
    await scheduler.stop(osAlarmId);
  }

  /// Runs [action] unless another user action is already in flight.
  Future<void> _once(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    try {
      await action();
    } finally {
      _busy = false;
    }
  }

  /// Silences [session]'s OS alarm and ends the session. For callers already
  /// inside [_once].
  Future<void> _stopNow(RingingSession session) async {
    _cancelTimer();
    final scheduler = await ref.read(alarmSchedulerProvider.future);
    await scheduler.stop(session.ringingOsAlarmId);
    state = null;
  }

  void _cancelTimer() {
    _silenceTimer?.cancel();
    _silenceTimer = null;
  }
}
