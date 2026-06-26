/// Fake [AudioPreview] for widget and golden tests.
///
/// Records every [play] / [stop] call for assertion; never touches
/// just_audio so this runs safely on the host runner.
library;

import 'package:wake/services/audio_preview_service.dart';

class FakeAudioPreview implements AudioPreview {
  /// All soundIds passed to [play], in call order.
  final List<String> playedIds = [];

  /// Number of times [stop] was called.
  int stopCount = 0;

  /// Whether [dispose] has been called.
  bool disposed = false;

  String? _previewingId;

  @override
  String? get previewingId => _previewingId;

  @override
  Future<void> play(String soundId) async {
    _previewingId = soundId;
    playedIds.add(soundId);
  }

  @override
  Future<void> stop() async {
    _previewingId = null;
    stopCount++;
  }

  @override
  void dispose() {
    disposed = true;
  }
}
