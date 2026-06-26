import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:wake/models/alarm_models.dart';

/// Hive-backed persistence for [AlarmGroup] records.
///
/// Groups are stored as JSON maps in a box keyed by [AlarmGroup.id].
/// A separate meta box persists the monotonic OS alarm-id counter.
///
/// Production usage:
/// ```dart
/// final repo = AlarmRepository();
/// await repo.init();              // uses Hive.initFlutter
/// ```
///
/// Test usage (inject a temp directory):
/// ```dart
/// final repo = AlarmRepository();
/// await repo.init(hivePath: dir.path);
/// ```
class AlarmRepository {
  static const _groupsBoxName = 'alarm_groups';
  static const _metaBoxName = 'alarm_meta';
  static const _counterKey = 'osAlarmIdCounter';

  /// Maximum valid Android request code (32-bit signed int).
  static const _maxOsAlarmId = 0x7FFFFFFF; // 2^31 - 1

  late Box<Map<dynamic, dynamic>> _groupsBox;
  late Box<dynamic> _metaBox;

  bool _initialized = false;

  /// Opens (or creates) the Hive boxes.
  ///
  /// If [hivePath] is provided, [Hive.init] is used with that path (good for
  /// tests). Otherwise, [Hive.initFlutter] is called for production.
  Future<void> init({String? hivePath}) async {
    if (_initialized) return;

    if (hivePath != null) {
      Hive.init(hivePath);
    } else {
      await Hive.initFlutter();
    }

    _groupsBox = await Hive.openBox<Map<dynamic, dynamic>>(_groupsBoxName);
    _metaBox = await Hive.openBox<dynamic>(_metaBoxName);
    _initialized = true;
  }

  /// Closes the Hive boxes. Call this when the repository is no longer needed
  /// (e.g. in tests via [addTearDown]).
  Future<void> close() async {
    if (!_initialized) return;
    await _groupsBox.close();
    await _metaBox.close();
    _initialized = false;
  }

  // ─── CRUD ──────────────────────────────────────────────────────────────────

  /// Returns all stored [AlarmGroup]s in insertion order.
  List<AlarmGroup> getAll() {
    return _groupsBox.values
        .map((raw) => AlarmGroup.fromJson(_toStringKeyedMap(raw)))
        .toList();
  }

  /// Returns the [AlarmGroup] with [id], or null if not found.
  AlarmGroup? getById(String id) {
    final raw = _groupsBox.get(id);
    if (raw == null) return null;
    return AlarmGroup.fromJson(_toStringKeyedMap(raw));
  }

  /// Inserts or replaces a group, stamping [AlarmGroup.updatedAt] with
  /// the current UTC time before writing.
  Future<void> upsert(AlarmGroup group) async {
    final stamped = group.copyWith(updatedAt: DateTime.now().toUtc());
    await _groupsBox.put(stamped.id, stamped.toJson());
  }

  /// Deletes the group with [id]. No-op if it does not exist.
  Future<void> delete(String id) async {
    await _groupsBox.delete(id);
  }

  // ─── OS Alarm ID counter ───────────────────────────────────────────────────

  /// Returns the next unique OS alarm request code.
  ///
  /// The counter is monotonic and persisted across app restarts so that
  /// previously issued ids are never reused (which would cause cancels to
  /// hit the wrong scheduled alarm).
  ///
  /// Throws [StateError] if the counter would exceed [_maxOsAlarmId]
  /// (Android 32-bit signed int limit). In practice this is unreachable for
  /// normal usage but is guarded per spec.
  int allocateOsAlarmId() {
    final current = (_metaBox.get(_counterKey) as int?) ?? 0;
    final next = current + 1;
    if (next > _maxOsAlarmId) {
      throw StateError(
        'osAlarmId counter overflow: next value $next exceeds '
        'the maximum Android request code ($_maxOsAlarmId). '
        'Delete stale groups to reclaim ids.',
      );
    }
    _metaBox.put(_counterKey, next);
    return next;
  }

  // ─── Onboarding flag ───────────────────────────────────────────────────────

  static const _onboardedKey = 'onboarded';

  /// Returns true once [setOnboarded] has been called (i.e. the user has
  /// completed the first-run permissions flow).
  bool isOnboarded() => _metaBox.get(_onboardedKey) as bool? ?? false;

  /// Marks onboarding as complete. Idempotent.
  Future<void> setOnboarded() async {
    await _metaBox.put(_onboardedKey, true);
  }

  // ─── Internal helpers ──────────────────────────────────────────────────────

  /// Hive may deserialize box values with [dynamic]-keyed maps (and lists
  /// containing such maps) after loading from disk. Recursively convert
  /// everything to [String]-keyed so [AlarmGroup.fromJson] can handle it.
  Map<String, dynamic> _toStringKeyedMap(Map<dynamic, dynamic> raw) {
    return raw.map((k, v) => MapEntry(k.toString(), _normalizeValue(v)));
  }

  dynamic _normalizeValue(dynamic v) {
    if (v is Map<dynamic, dynamic>) return _toStringKeyedMap(v);
    if (v is List<dynamic>) return v.map(_normalizeValue).toList();
    return v;
  }
}
