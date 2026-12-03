import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:wake/services/sound_library.dart';

void main() {
  late Directory docs;
  late FileSoundLibrary library;

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('wake_sounds');
    library = FileSoundLibrary(docs);
  });
  tearDown(() => docs.delete(recursive: true));

  final bytes = Uint8List.fromList([1, 2, 3]);

  test('imports under a sanitized name and lists it', () async {
    final id = await library.importSound(name: 'My Rain!.MP3', bytes: bytes);

    expect(id, 'file:My_Rain_.MP3');
    expect(await library.exists(id), isTrue);
    expect(await library.list(), [id]);
    expect(await File(library.absolutePath(id)).readAsBytes(), bytes);
  });

  test('a taken name gets a numeric suffix', () async {
    await library.importSound(name: 'My Rain!.MP3', bytes: bytes);
    final second = await library.importSound(name: 'My Rain!.MP3', bytes: bytes);

    expect(second, 'file:My_Rain_-2.MP3');
  });

  test('refuses a file type that will not play', () async {
    await expectLater(
      library.importSound(name: 'notes.txt', bytes: bytes),
      throwsA(isA<SoundImportException>()),
    );
    expect(await library.list(), isEmpty);
  });

  test('refuses a file over 20 MB', () async {
    await expectLater(
      library.importSound(
        name: 'long.wav',
        bytes: Uint8List(21 * 1024 * 1024),
      ),
      throwsA(isA<SoundImportException>()),
    );
  });

  test('a missing imported sound does not exist', () async {
    expect(await library.exists('file:gone.mp3'), isFalse);
  });
}
