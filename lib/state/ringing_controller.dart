/// Ringing-session controller — the runtime state behind the Dawn ringing
/// screen.
///
/// Holds a nullable [RingingSession]; null means nothing is ringing. Inject
/// via [ringingControllerProvider]. No Flutter, no OS imports — fully
/// host-testable.
///
/// ## Lifecycle
/// 1. Native alarm fires → platform wiring calls [present] with the group +
///    alarm id.
/// 2. Controller computes [RingPosition], sets [state], and starts the
///    auto-silence timer.
/// 3. User action:
///    - [stop] — silence THIS alarm; session ends; chain untouched.
///    - [snooze] — re-fire once at `now + snoozeDuration`; chain keeps running;
///      session stays active with [RingingSession.snoozed] = true.
///    - [stopAllRemaining] — "I'm up"; cancels today's chain; session ends.
/// 4. If ignored: after [AlarmGroup.ringDuration] the auto-silence timer fires,
///    marks [RingingSession.missed] = true (for wake stats), and leaves the
///    session visible so the UI and stats layer can observe the miss. The chain
///    is NOT cancelled (next alarm fires on its own schedule).
library;

import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/services/ring_position.dart';
import 'package:wake/state/alarm_scheduler_provider.dart';
import 'package:wake/state/clock_provider.dart';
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

  /// True after [RingingController.snooze] — the chain keeps running.
  final bool snoozed;

  /// True after the auto-silence timer fires — alarm was ignored.
  /// The chain is NOT cancelled; this is information for wake stats.
  final bool missed;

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
      snoozed: snoozed ?? this.snoozed,
      missed: missed ?? this.missed,
    );
  }

  @override
  String toString() =>
      'RingingSession(alarm: ${alarm.id}, position: $position, '
      'snoozed: $snoozed, missed: $missed)';
}

// ─── RingingController ────────────────────────────────────────────────────────

/// Riverpod [Notifier] backing the Dawn ringing screen.
///
/// State is [RingingSession?] — null when nothing is ringing.
/// Kept alive so the session survives navigation rebuilds during ringing.
@Riverpod(keepAlive: true)
class RingingController extends _$RingingController {
  Timer? _silenceTimer;

  @override
  RingingSession? build() => null;

  // ─── Actions ────────────────────────────────────────────────────────────────

  /// Starts a ringing session for [firingAlarmId] within [group].
  ///
  /// Cancels any previous session's auto-silence timer, computes the chain
  /// position, stamps [RingingSession.startedAt] from [clockProvider], and
  /// starts the [AlarmGroup.ringDuration] auto-silence timer.
  ///
  /// Throws [ArgumentError] if [firingAlarmId] is not in [group].
  void present({
    required AlarmGroup group,
    required String firingAlarmId,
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
    );

    final factory = ref.read(timerFactoryProvider);
    _silenceTimer = factory(group.ringDuration, _onAutoSilence);
  }

  /// Silences this alarm only. Session ends; chain is untouched.
  ///
  /// Build-spec §4 "Stop (single)" — independent dismiss is the default.
  /// Silences the currently-ringing OS alarm through the scheduler before
  /// clearing state — the `alarm` plugin keeps the foreground-service audio
  /// playing until the alarm is explicitly stopped.
  Future<void> stop() async {
    final session = state;
    if (session == null) return;
    _cancelTimer();
    final scheduler = await ref.read(alarmSchedulerProvider.future);
    await scheduler.stop(session.alarm.osAlarmId);
    state = null;
  }

  /// Re-fires the current alarm once at `now + group.snoozeDuration`.
  ///
  /// The chain keeps running underneath. [RingingSession.snoozed] is set to
  /// true so the UI can show a "snoozed" chip.
  Future<void> snooze() async {
    final session = state;
    if (session == null) return;

    // The alarm is handled (snoozed), not ignored — cancel the auto-silence
    // timer so it can't later mark this session `missed`.
    _cancelTimer();
    final scheduler = await ref.read(alarmSchedulerProvider.future);
    // Silence the currently-ringing chain alarm before scheduling the re-fire,
    // otherwise the foreground-service audio keeps playing under the snooze.
    await scheduler.stop(session.alarm.osAlarmId);
    await scheduler.snooze(
      alarm: session.alarm,
      group: session.group,
      duration: session.group.snoozeDuration,
    );
    state = session.copyWith(snoozed: true);
  }

  /// "I'm up" — cancels all of this group's alarms still pending today.
  ///
  /// Session ends. The group stays armed for future recurrence (handled by the
  /// scheduler implementation). Build-spec §4 "Stop all remaining".
  Future<void> stopAllRemaining() async {
    final session = state;
    if (session == null) return;

    _cancelTimer();
    final scheduler = await ref.read(alarmSchedulerProvider.future);
    await scheduler.stopAllRemaining(session.group);
    state = null;
  }

  // ─── Private ────────────────────────────────────────────────────────────────

  /// Called when the [AlarmGroup.ringDuration] timer fires with no user action.
  ///
  /// Marks [RingingSession.missed] = true (build-spec §4 "Ignored"). Does NOT
  /// cancel the chain — the next alarm fires on its own schedule.
  void _onAutoSilence() {
    final session = state;
    if (session == null) return;
    state = session.copyWith(missed: true);
  }

  void _cancelTimer() {
    _silenceTimer?.cancel();
    _silenceTimer = null;
  }
}
