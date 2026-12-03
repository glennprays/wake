/// Imported alarm sounds: user audio files copied into the app documents dir.
///
/// Files live under `<documents>/sounds/` so the `alarm` plugin can play them
/// by the documents-relative path [alarmAudioPath] returns.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:wake/services/sound_catalog.dart';

const maxImportedSoundBytes = 20 * 1024 * 1024;
const importableSoundExtensions = {'mp3', 'm4a', 'aac', 'ogg', 'wav', 'flac'};

/// A sound file could not be imported; [message] points at the fix.
class SoundImportException implements Exception {
  const SoundImportException(this.message);
  final String message;

  @override
  String toString() => message;
}

abstract interface class SoundLibrary {
  /// Imported sound ids, sorted by file name.
  Future<List<String>> list();

  Future<bool> exists(String soundId);

  String absolutePath(String soundId);

  /// Copies [bytes] in under a sanitized, unique version of [name] and returns
  /// the new sound id.
  Future<String> importSound({required String name, required Uint8List bytes});
}

class FileSoundLibrary implements SoundLibrary {
  FileSoundLibrary(Directory documentsDir)
      : _dir = Directory('${documentsDir.path}/$importedSoundDir');

  final Directory _dir;

  @override
  Future<List<String>> list() async {
    if (!await _dir.exists()) return const [];
    final names = [
      await for (final e in _dir.list())
        if (e is File) e.uri.pathSegments.last,
    ]..sort();
    return [for (final n in names) importedSoundId(n)];
  }

  @override
  Future<bool> exists(String soundId) => File(absolutePath(soundId)).exists();

  @override
  String absolutePath(String soundId) =>
      '${_dir.path}/${importedFileName(soundId)}';

  @override
  Future<String> importSound({
    required String name,
    required Uint8List bytes,
  }) async {
    final base = name.split(RegExp(r'[/\\]')).last;
    final dot = base.lastIndexOf('.');
    final ext = dot < 0 ? '' : base.substring(dot + 1);
    if (!importableSoundExtensions.contains(ext.toLowerCase())) {
      throw const SoundImportException(
        "That file type won't play. Pick an mp3, m4a, ogg, wav or flac.",
      );
    }
    if (bytes.length > maxImportedSoundBytes) {
      throw const SoundImportException(
        'That file is too large. Pick one under 20 MB.',
      );
    }
    final safe = base.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final stem = safe.substring(0, safe.length - ext.length - 1);
    await _dir.create(recursive: true);
    var fileName = safe;
    for (var n = 2; await File('${_dir.path}/$fileName').exists(); n++) {
      fileName = '$stem-$n.$ext';
    }
    await File('${_dir.path}/$fileName').writeAsBytes(bytes, flush: true);
    return importedSoundId(fileName);
  }
}
