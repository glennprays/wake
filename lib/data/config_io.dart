/// JSON export / import of Wake's alarm configuration (build-spec §2 — "Export /
/// import config as JSON", portable backups; the user is a dev).
///
/// Pure serialization over the locked model's [AlarmGroup.toJson]/[fromJson].
/// Symmetric: [importConfig] of [exportConfig]'s output yields equal groups.
/// How an import merges into existing state (osAlarmId collisions, dedupe) is a
/// repository/UI concern handled where import is wired — this layer stays pure.
library;

import 'dart:convert';

import 'package:wake/models/alarm_models.dart';

/// Current on-disk config schema version. Bump when the document shape changes.
const int kWakeConfigVersion = 1;

/// Thrown when [importConfig] is given malformed or unsupported config text.
class ConfigImportException implements Exception {
  ConfigImportException(this.message);

  final String message;

  @override
  String toString() => 'ConfigImportException: $message';
}

/// Serializes [groups] into a pretty-printed JSON document with a version header.
///
/// [exportedAt] defaults to now; it is stored as UTC ISO-8601 and is purely
/// informational (ignored on import).
String exportConfig(List<AlarmGroup> groups, {DateTime? exportedAt}) {
  final doc = <String, dynamic>{
    'app': 'wake',
    'version': kWakeConfigVersion,
    'exportedAt': (exportedAt ?? DateTime.now()).toUtc().toIso8601String(),
    'groups': groups.map((g) => g.toJson()).toList(),
  };
  return const JsonEncoder.withIndent('  ').convert(doc);
}

/// Parses a config document produced by [exportConfig] back into groups.
///
/// Throws [ConfigImportException] on invalid JSON, a non-object top level, a
/// missing/unsupported `version`, a missing/malformed `groups` array, or a
/// malformed group entry.
List<AlarmGroup> importConfig(String jsonStr) {
  final Object? decoded;
  try {
    decoded = jsonDecode(jsonStr);
  } on FormatException catch (e) {
    throw ConfigImportException('not valid JSON: ${e.message}');
  }

  if (decoded is! Map<String, dynamic>) {
    throw ConfigImportException('expected a JSON object at the top level');
  }

  final version = decoded['version'];
  if (version is! int) {
    throw ConfigImportException('missing or non-integer "version"');
  }
  if (version > kWakeConfigVersion) {
    throw ConfigImportException(
      'unsupported config version $version (this build supports up to '
      '$kWakeConfigVersion)',
    );
  }

  final rawGroups = decoded['groups'];
  if (rawGroups is! List) {
    throw ConfigImportException('missing or malformed "groups" array');
  }

  try {
    return rawGroups
        .map((e) => AlarmGroup.fromJson(e as Map<String, dynamic>))
        .toList();
  } catch (e) {
    throw ConfigImportException('a group entry is malformed: $e');
  }
}
