/// Core data model for Wake's alarm groups and individual alarms.
///
/// Pure Dart — no Flutter, no OS, no codegen dependencies.
/// Both classes are immutable with [copyWith], [toJson], [fromJson].
///
/// **Clearing nullable fields:** a bare `null` argument to [copyWith] means "leave
/// unchanged". To set a nullable field back to null, pass its matching `clear*` flag:
/// [Alarm.copyWith] `clearLabel`; [AlarmGroup.copyWith] `clearWakeProofType` and
/// `clearSkipDate` (e.g. switching a group wake-proof → tap, or clearing a consumed
/// skip date per build-spec §4).
library;

// ─── Enums ────────────────────────────────────────────────────────────────────

enum Weekday { monday, tuesday, wednesday, thursday, friday, saturday, sunday }

enum DismissMode { tap, wakeProof }

enum WakeProofType { math, shake, qr }

// ─── Alarm ────────────────────────────────────────────────────────────────────

/// One step in an alarm chain.
///
/// [timeMinutes] is the canonical stored field (minutes since midnight, 0–1439).
/// Use [hour] and [minute] for display convenience.
class Alarm {
  const Alarm({
    required this.id,
    required this.osAlarmId,
    required this.timeMinutes,
    this.label,
    this.enabled = true,
    required this.order,
  })  : assert(timeMinutes >= 0 && timeMinutes <= 1439,
            'timeMinutes must be 0 to 1439');

  final String id;

  /// Stable OS request code allocated from a persisted counter.
  final int osAlarmId;

  /// Minutes since midnight. 0 = 00:00, 1439 = 23:59.
  final int timeMinutes;

  /// Convenience accessor — no Flutter import required.
  int get hour => timeMinutes ~/ 60;

  /// Convenience accessor — no Flutter import required.
  int get minute => timeMinutes % 60;

  final String? label;
  final bool enabled;
  final int order;

  // ─── copyWith ──────────────────────────────────────────────────────────────

  Alarm copyWith({
    String? id,
    int? osAlarmId,
    int? timeMinutes,
    String? label,
    bool clearLabel = false,
    bool? enabled,
    int? order,
  }) {
    return Alarm(
      id: id ?? this.id,
      osAlarmId: osAlarmId ?? this.osAlarmId,
      timeMinutes: timeMinutes ?? this.timeMinutes,
      label: clearLabel ? null : (label ?? this.label),
      enabled: enabled ?? this.enabled,
      order: order ?? this.order,
    );
  }

  // ─── Serialization ─────────────────────────────────────────────────────────

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'osAlarmId': osAlarmId,
      'timeMinutes': timeMinutes,
      if (label != null) 'label': label,
      'enabled': enabled,
      'order': order,
    };
  }

  factory Alarm.fromJson(Map<String, dynamic> json) {
    return Alarm(
      id: json['id'] as String,
      osAlarmId: json['osAlarmId'] as int,
      timeMinutes: json['timeMinutes'] as int,
      label: json['label'] as String?,
      enabled: json['enabled'] as bool? ?? true,
      order: json['order'] as int,
    );
  }

  // ─── Equality ──────────────────────────────────────────────────────────────

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! Alarm) return false;
    return id == other.id &&
        osAlarmId == other.osAlarmId &&
        timeMinutes == other.timeMinutes &&
        label == other.label &&
        enabled == other.enabled &&
        order == other.order;
  }

  @override
  int get hashCode => Object.hash(id, osAlarmId, timeMinutes, label, enabled, order);

  @override
  String toString() {
    return 'Alarm(id: $id, osAlarmId: $osAlarmId, '
        'time: $hour:${minute.toString().padLeft(2, '0')}, '
        'label: $label, enabled: $enabled, order: $order)';
  }
}

// ─── AlarmGroup ───────────────────────────────────────────────────────────────

/// A named set of staggered alarms (the chain).
///
/// [enabled] indicates the group is armed — i.e., its alarms are scheduled.
/// Default is false; a group is armed explicitly by the user.
///
/// [repeatDays] empty set means one-shot (next occurrence only).
class AlarmGroup {
  const AlarmGroup({
    required this.id,
    required this.name,
    this.enabled = false,
    required this.alarms,
    this.repeatDays = const {},
    this.dismissMode = DismissMode.tap,
    this.wakeProofType,
    this.snoozeEnabled = true,
    this.snoozeDuration = const Duration(minutes: 5),
    this.ringDuration = const Duration(seconds: 60),
    this.volumeFadeIn = const Duration(seconds: 8),
    this.escalate = false,
    this.soundId = 'pulse',
    this.skipDate,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;

  /// True when the group is armed (all enabled alarms are scheduled).
  final bool enabled;

  /// The ordered chain of alarms.
  final List<Alarm> alarms;

  /// Days the group recurs on. Empty = one-shot.
  final Set<Weekday> repeatDays;

  final DismissMode dismissMode;

  /// Required when [dismissMode] is [DismissMode.wakeProof].
  final WakeProofType? wakeProofType;

  final bool snoozeEnabled;

  /// How long to snooze when the user hits snooze. Default 5 minutes.
  final Duration snoozeDuration;

  /// How long a single alarm rings before auto-silencing. Default 60 seconds.
  final Duration ringDuration;

  /// Duration over which volume fades in. Default 8 seconds.
  final Duration volumeFadeIn;

  /// Whether later alarms in the chain ring louder / longer.
  final bool escalate;

  /// Sound asset identifier. Default 'pulse'.
  final String soundId;

  /// When set, the group will not schedule occurrences on this date.
  /// Cleared after the date passes.
  final DateTime? skipDate;

  final DateTime createdAt;
  final DateTime updatedAt;

  // ─── copyWith ──────────────────────────────────────────────────────────────

  AlarmGroup copyWith({
    String? id,
    String? name,
    bool? enabled,
    List<Alarm>? alarms,
    Set<Weekday>? repeatDays,
    DismissMode? dismissMode,
    WakeProofType? wakeProofType,
    bool clearWakeProofType = false,
    bool? snoozeEnabled,
    Duration? snoozeDuration,
    Duration? ringDuration,
    Duration? volumeFadeIn,
    bool? escalate,
    String? soundId,
    DateTime? skipDate,
    bool clearSkipDate = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return AlarmGroup(
      id: id ?? this.id,
      name: name ?? this.name,
      enabled: enabled ?? this.enabled,
      alarms: alarms ?? this.alarms,
      repeatDays: repeatDays ?? this.repeatDays,
      dismissMode: dismissMode ?? this.dismissMode,
      wakeProofType:
          clearWakeProofType ? null : (wakeProofType ?? this.wakeProofType),
      snoozeEnabled: snoozeEnabled ?? this.snoozeEnabled,
      snoozeDuration: snoozeDuration ?? this.snoozeDuration,
      ringDuration: ringDuration ?? this.ringDuration,
      volumeFadeIn: volumeFadeIn ?? this.volumeFadeIn,
      escalate: escalate ?? this.escalate,
      soundId: soundId ?? this.soundId,
      skipDate: clearSkipDate ? null : (skipDate ?? this.skipDate),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  // ─── Serialization ─────────────────────────────────────────────────────────

  Map<String, dynamic> toJson() {
    // Sort Weekday by enum index for stable ordering.
    final sortedDays = repeatDays.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    return {
      'id': id,
      'name': name,
      'enabled': enabled,
      'alarms': alarms.map((a) => a.toJson()).toList(),
      'repeatDays': sortedDays.map((d) => d.name).toList(),
      'dismissMode': dismissMode.name,
      if (wakeProofType != null) 'wakeProofType': wakeProofType!.name,
      'snoozeEnabled': snoozeEnabled,
      'snoozeDuration': snoozeDuration.inSeconds,
      'ringDuration': ringDuration.inSeconds,
      'volumeFadeIn': volumeFadeIn.inSeconds,
      'escalate': escalate,
      'soundId': soundId,
      if (skipDate != null) 'skipDate': skipDate!.toUtc().toIso8601String(),
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory AlarmGroup.fromJson(Map<String, dynamic> json) {
    final alarmList = (json['alarms'] as List<dynamic>)
        .map((e) => Alarm.fromJson(e as Map<String, dynamic>))
        .toList();

    final dayNames = (json['repeatDays'] as List<dynamic>?)
            ?.map((e) => e as String)
            .toList() ??
        [];
    final repeatDays =
        dayNames.map((n) => Weekday.values.byName(n)).toSet();

    final wakeProofRaw = json['wakeProofType'] as String?;
    final skipRaw = json['skipDate'] as String?;

    return AlarmGroup(
      id: json['id'] as String,
      name: json['name'] as String,
      enabled: json['enabled'] as bool? ?? false,
      alarms: alarmList,
      repeatDays: repeatDays,
      dismissMode: DismissMode.values
          .byName(json['dismissMode'] as String? ?? DismissMode.tap.name),
      wakeProofType:
          wakeProofRaw != null ? WakeProofType.values.byName(wakeProofRaw) : null,
      snoozeEnabled: json['snoozeEnabled'] as bool? ?? true,
      snoozeDuration:
          Duration(seconds: json['snoozeDuration'] as int? ?? 300),
      ringDuration:
          Duration(seconds: json['ringDuration'] as int? ?? 60),
      volumeFadeIn:
          Duration(seconds: json['volumeFadeIn'] as int? ?? 8),
      escalate: json['escalate'] as bool? ?? false,
      soundId: json['soundId'] as String? ?? 'pulse',
      skipDate: skipRaw != null ? DateTime.parse(skipRaw).toUtc() : null,
      createdAt: DateTime.parse(json['createdAt'] as String).toUtc(),
      updatedAt: DateTime.parse(json['updatedAt'] as String).toUtc(),
    );
  }

  // ─── Equality ──────────────────────────────────────────────────────────────

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! AlarmGroup) return false;
    if (id != other.id ||
        name != other.name ||
        enabled != other.enabled ||
        repeatDays.length != other.repeatDays.length ||
        dismissMode != other.dismissMode ||
        wakeProofType != other.wakeProofType ||
        snoozeEnabled != other.snoozeEnabled ||
        snoozeDuration != other.snoozeDuration ||
        ringDuration != other.ringDuration ||
        volumeFadeIn != other.volumeFadeIn ||
        escalate != other.escalate ||
        soundId != other.soundId ||
        skipDate != other.skipDate ||
        createdAt != other.createdAt ||
        updatedAt != other.updatedAt ||
        alarms.length != other.alarms.length) {
      return false;
    }
    // Check set equality
    if (!repeatDays.containsAll(other.repeatDays)) return false;
    // Check list equality element-by-element
    for (var i = 0; i < alarms.length; i++) {
      if (alarms[i] != other.alarms[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll([
        id,
        name,
        enabled,
        Object.hashAll(alarms),
        Object.hashAll(repeatDays.toList()..sort((a, b) => a.index.compareTo(b.index))),
        dismissMode,
        wakeProofType,
        snoozeEnabled,
        snoozeDuration,
        ringDuration,
        volumeFadeIn,
        escalate,
        soundId,
        skipDate,
        createdAt,
        updatedAt,
      ]);

  @override
  String toString() {
    return 'AlarmGroup(id: $id, name: $name, enabled: $enabled, '
        'alarms: ${alarms.length}, repeatDays: $repeatDays)';
  }
}
