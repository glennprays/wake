import 'package:flutter_test/flutter_test.dart';
import 'package:wake/services/sound_catalog.dart';

void main() {
  test('bundled ids resolve to their asset', () {
    expect(alarmAudioPath('pulse'), 'assets/sounds/pulse.mp3');
    expect(isBundledSound('beacon'), isTrue);
    expect(soundLabel('dawn_chorus'), 'Dawn Chorus');
  });

  test('default and legacy phone ids fall back to the device tone', () {
    expect(alarmAudioPath(systemDefaultSoundId), isNull);
    expect(alarmAudioPath('system_cesium'), isNull);
    expect(soundLabel('system_cesium'), 'Default alarm');
  });

  test('imported ids resolve under the documents-relative sounds dir', () {
    final id = importedSoundId('rain.mp3');
    expect(id, 'file:rain.mp3');
    expect(isImportedSound(id), isTrue);
    expect(importedFileName(id), 'rain.mp3');
    expect(alarmAudioPath(id), 'sounds/rain.mp3');
    expect(soundLabel(id), 'rain');
  });
}
