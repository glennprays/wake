/// Providers for imported alarm sounds and the audio-file picker.
library;

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:wake/services/sound_library.dart';

part 'sound_library_provider.g.dart';

@Riverpod(keepAlive: true)
Future<SoundLibrary> soundLibrary(Ref ref) async =>
    FileSoundLibrary(await getApplicationDocumentsDirectory());

/// Imported sound ids, sorted by file name.
@riverpod
Future<List<String>> importedSounds(Ref ref) async {
  final library = await ref.watch(soundLibraryProvider.future);
  return library.list();
}

/// Lets the user pick one audio file; null when cancelled.
typedef PickAudioFile = Future<({String name, Uint8List bytes})?> Function();

@riverpod
PickAudioFile pickAudioFile(Ref ref) => () async {
      final file = await FilePicker.pickFile(type: FileType.audio);
      if (file == null) return null;
      // Refuse before reading a huge file into memory.
      if ((await file.length() ?? 0) > maxImportedSoundBytes) {
        throw const SoundImportException(
          'That file is too large. Pick one under 20 MB.',
        );
      }
      return (name: file.name, bytes: await file.readAsBytes());
    };
