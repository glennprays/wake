/// Golden test for [SoundPickerScreen].
///
/// Renders the picker with `pulse` selected and previewing (EQ bars visible
/// in their frozen reduced-motion state) at phone size (393×852) and
/// compares to the baseline PNG.
///
/// **Font loading:** bundled OTF fonts are loaded via [FontLoader] in
/// [setUpAll] so Clash Display and General Sans render (not Ahem fallback).
///
/// **Generating baselines:**
///   flutter test --update-goldens test/ui/sound_picker_golden_test.dart
///
/// **Checking fidelity:**
///   flutter test test/ui/sound_picker_golden_test.dart
@Tags(['golden'])
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wake/state/audio_preview_provider.dart';
import 'package:wake/state/sound_library_provider.dart';
import 'package:wake/theme/app_theme.dart';
import 'package:wake/ui/editor/sound_picker_screen.dart';

import '../support/fake_audio_preview.dart';

// ─── Font loading ─────────────────────────────────────────────────────────────

Future<void> _loadFonts() async {
  final fontData = <String, List<String>>{
    'ClashDisplay': [
      'assets/fonts/ClashDisplay-Semibold.otf',
      'assets/fonts/ClashDisplay-Bold.otf',
    ],
    'GeneralSans': [
      'assets/fonts/GeneralSans-Regular.otf',
      'assets/fonts/GeneralSans-Medium.otf',
      'assets/fonts/GeneralSans-Semibold.otf',
    ],
  };

  for (final entry in fontData.entries) {
    final loader = FontLoader(entry.key);
    for (final path in entry.value) {
      loader.addFont(
        rootBundle.load(path).then((data) => data.buffer.asByteData()),
      );
    }
    await loader.load();
  }
}

// ─── Widget wrapper ───────────────────────────────────────────────────────────

Widget _wrap({required FakeAudioPreview fake, required String soundId}) {
  return ProviderScope(
    overrides: [
      audioPreviewServiceProvider.overrideWithValue(fake),
      importedSoundsProvider.overrideWith((ref) async => <String>[]),
    ],
    child: MaterialApp(
      theme: buildWakeTheme(),
      darkTheme: buildWakeTheme(),
      themeMode: ThemeMode.dark,
      debugShowCheckedModeBanner: false,
      // Disable animations for deterministic golden snapshots.
      // EQ bars render in their frozen state (scaleY .7) under reduced motion.
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: SoundPickerScreen(soundId: soundId),
    ),
  );
}

// ─── Golden test ──────────────────────────────────────────────────────────────

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
  });

  // Phone-sized surface: 393×852 logical pixels at 3× density.
  const phoneSize = Size(393, 852);

  testWidgets(
    'golden: sound picker — pulse selected + previewing',
    (tester) async {
      final fake = FakeAudioPreview();

      tester.view.physicalSize = phoneSize * 3;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_wrap(fake: fake, soundId: 'pulse'));

      // Pump enough frames for Riverpod providers and postFrameCallbacks.
      for (var i = 0; i < 6; i++) {
        await tester.pump();
      }

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/sound_picker.png'),
      );
    },
  );
}
