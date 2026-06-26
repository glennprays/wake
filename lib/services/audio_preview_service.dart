/// In-app audio preview service for the sound picker.
///
/// **Scope:** This service handles **IN-APP PREVIEW only** — short, looping
/// samples that play while the user browses sounds in [SoundPickerScreen].
///
/// The *actual alarm audio* (8 s fade-in, full ring duration, plays over lock
/// screen) is handled natively by the `alarm` package via
/// [AlarmSettingsMapper]. That code path is never touched by this service.
library;

import 'package:just_audio/just_audio.dart';

// ─── Interface ────────────────────────────────────────────────────────────────

/// Contract for in-app audio preview (sound picker only).
///
/// Implementations must be safe to call from the UI thread:
/// - [play] replaces any active preview.
/// - [stop] silences immediately.
/// - [previewingId] returns the currently-active soundId (null when idle).
/// - All methods fail silently on host runners that lack audio support.
abstract class AudioPreview {
  /// The soundId currently being previewed, or null when idle.
  String? get previewingId;

  /// Starts a looping preview for [soundId].
  ///
  /// Loads `assets/sounds/<soundId>.mp3`. If the asset is missing (e.g.
  /// a system-sound id) or the platform has no audio device, the error is
  /// caught silently and [previewingId] stays null.
  Future<void> play(String soundId);

  /// Stops the current preview immediately.
  Future<void> stop();

  /// Releases all held resources (e.g. the underlying [AudioPlayer]).
  void dispose();
}

// ─── just_audio implementation ────────────────────────────────────────────────

/// [just_audio]-backed [AudioPreview].
///
/// Loops the asset at full volume; errors (no audio device, asset not found)
/// are caught and silenced so the picker is usable on a host runner.
///
/// NOTE: Playback only works on a real device / emulator with audio support.
/// On CI / host-test runners, this class is replaced by [FakeAudioPreview]
/// injected via `audioPreviewServiceProvider.overrideWithValue(...)`.
class JustAudioPreview implements AudioPreview {
  JustAudioPreview() : _player = AudioPlayer();

  final AudioPlayer _player;
  String? _previewingId;

  @override
  String? get previewingId => _previewingId;

  @override
  Future<void> play(String soundId) async {
    try {
      _previewingId = soundId;
      await _player.stop();
      await _player.setLoopMode(LoopMode.one);
      await _player.setAudioSource(
        AudioSource.asset('assets/sounds/$soundId.mp3'),
      );
      // Fire-and-forget: the future resolves only when playback ends/is stopped.
      _player.play().catchError((_) {}); // ignore: discarded_futures
    } catch (_) {
      // Silence: missing asset (system sounds), no audio hardware, etc.
      _previewingId = null;
    }
  }

  @override
  Future<void> stop() async {
    _previewingId = null;
    try {
      await _player.stop();
    } catch (_) {}
  }

  @override
  void dispose() {
    _player.dispose();
  }
}
