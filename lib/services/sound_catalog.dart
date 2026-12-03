/// Pure catalog of alarm sound ids → playable audio paths and display labels.
///
/// Three id families:
/// - bundled (`pulse`, …): an asset under `assets/sounds/`;
/// - imported (`file:<fileName>`): a user file copied into the app documents
///   dir under [importedSoundDir];
/// - anything else (`system_default`, legacy `system_*`): the device's default
///   alarm tone.
library;

const systemDefaultSoundId = 'system_default';

/// Prefix marking an imported sound id: `file:<fileName>`.
const importedSoundPrefix = 'file:';

/// Directory, relative to the app documents dir, holding imported sounds.
const importedSoundDir = 'sounds';

/// Bundled wake sounds as `(id, label)`, in picker order.
const bundledSounds = <(String, String)>[
  ('pulse', 'Pulse'),
  ('dawn_chorus', 'Dawn Chorus'),
  ('sonar', 'Sonar'),
  ('ascend', 'Ascend'),
  ('tremor', 'Tremor'),
  ('beacon', 'Beacon'),
];

bool isBundledSound(String id) => bundledSounds.any((s) => s.$1 == id);

bool isImportedSound(String id) => id.startsWith(importedSoundPrefix);

String importedSoundId(String fileName) => '$importedSoundPrefix$fileName';

String importedFileName(String id) => id.substring(importedSoundPrefix.length);

/// The `alarm` plugin audio path for [id]: an asset path for bundled sounds, a
/// documents-relative path for imported ones, null for the device default.
String? alarmAudioPath(String id) {
  if (isBundledSound(id)) return 'assets/sounds/$id.mp3';
  if (isImportedSound(id)) return '$importedSoundDir/${importedFileName(id)}';
  return null;
}

/// Display label for [id].
String soundLabel(String id) {
  for (final (soundId, label) in bundledSounds) {
    if (soundId == id) return label;
  }
  if (isImportedSound(id)) {
    final name = importedFileName(id);
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }
  return 'Default alarm';
}
