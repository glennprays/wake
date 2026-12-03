/// Riverpod provider for the sound picker's [AudioPreview] service.
///
/// Auto-disposed when the picker is popped (no active watchers), which stops
/// any in-progress preview and releases the [just_audio.AudioPlayer].
///
/// **Tests:** override at [ProviderScope] construction with a fake:
/// ```dart
/// audioPreviewServiceProvider.overrideWithValue(FakeAudioPreview())
/// ```
library;

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:wake/services/audio_preview_service.dart';
import 'package:wake/state/sound_library_provider.dart';

part 'audio_preview_provider.g.dart';

/// Provides the [AudioPreview] service scoped to the sound picker screen.
///
/// The provider is auto-disposed (no `keepAlive`) so the audio player is
/// cleaned up automatically when the picker route is popped.
@riverpod
AudioPreview audioPreviewService(Ref ref) {
  final library = ref.watch(soundLibraryProvider).value;
  final svc = JustAudioPreview(filePathFor: library?.absolutePath);
  ref.onDispose(svc.dispose);
  return svc;
}
