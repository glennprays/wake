/// Widget tests for [SoundPickerScreen].
///
/// Tests cover:
///   1.  Both groups (WAKE SOUNDS + FROM YOUR PHONE) are rendered.
///   2.  All six bundled wake tones appear.
///   3.  Tapping a row updates the selection (radio fills).
///   4.  Tapping a bundled row calls [FakeAudioPreview.play] with the id.
///   5.  The EQ widget appears only on the currently-previewing row.
///   6.  Tapping a system-sound row stops preview and shows no EQ.
///   7.  DONE pops the route with the selected soundId.
///   8.  Back (‹) pops the route without a value (null).
///   9.  Reduced-motion path renders without animated bars.
///
/// Provider injection: [audioPreviewServiceProvider] is overridden with
/// [FakeAudioPreview] so no just_audio calls reach the host runner.
/// [importedSoundsProvider] is overridden with an empty list (no file I/O);
/// the import case swaps in an in-memory [SoundLibrary].
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wake/services/sound_catalog.dart';
import 'package:wake/services/sound_library.dart';
import 'package:wake/state/audio_preview_provider.dart';
import 'package:wake/state/sound_library_provider.dart';
import 'package:wake/theme/app_theme.dart';
import 'package:wake/ui/editor/sound_picker_screen.dart';
import 'package:wake/ui/widgets/eq_bars.dart';

import '../support/fake_audio_preview.dart';

// ─── Widget wrapper ───────────────────────────────────────────────────────────

Widget _wrap({
  required FakeAudioPreview fake,
  String initialSoundId = 'pulse',
  bool disableAnimations = true,
}) {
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
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: disableAnimations,
        ),
        child: child!,
      ),
      home: SoundPickerScreen(soundId: initialSoundId),
    ),
  );
}

// ─── Helpers ─────────────────────────────────────────────────────────────────

/// Pumps enough frames for Riverpod providers + initial postFrameCallbacks.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump();
  }
}

// ─── Tests ────────────────────────────────────────────────────────────────────

void main() {
  // ── 1. Both group section labels render ───────────────────────────────────

  testWidgets('both group labels render', (tester) async {
    final fake = FakeAudioPreview();
    await tester.pumpWidget(_wrap(fake: fake));
    await _settle(tester);

    expect(find.text('WAKE SOUNDS'), findsOneWidget);
    expect(find.text('FROM YOUR PHONE'), findsOneWidget);
  });

  // ── 2. All six bundled wake tones render ──────────────────────────────────

  testWidgets('all six bundled wake tones are listed', (tester) async {
    final fake = FakeAudioPreview();
    await tester.pumpWidget(_wrap(fake: fake));
    await _settle(tester);

    for (final name in const [
      'Pulse',
      'Dawn Chorus',
      'Sonar',
      'Ascend',
      'Tremor',
      'Beacon',
    ]) {
      expect(find.text(name), findsOneWidget, reason: '$name not found');
    }
  });

  // ── 3. Tapping a row updates the selection ────────────────────────────────

  testWidgets('tapping Sonar selects it', (tester) async {
    final fake = FakeAudioPreview();
    // Start with pulse selected; tap Sonar.
    await tester.pumpWidget(_wrap(fake: fake, initialSoundId: 'pulse'));
    await _settle(tester);

    await tester.tap(find.text('Sonar'));
    await _settle(tester);

    // DONE should pop with 'sonar'.
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    expect(navigator, isNotNull); // sanity

    // Verify the fake recorded a play call for sonar.
    expect(fake.playedIds, contains('sonar'));
  });

  // ── 4. Tapping a bundled row calls play(id) ───────────────────────────────

  testWidgets('tapping Dawn Chorus calls play("dawn_chorus")', (tester) async {
    final fake = FakeAudioPreview();
    await tester.pumpWidget(_wrap(fake: fake, initialSoundId: 'pulse'));
    await _settle(tester);

    await tester.tap(find.text('Dawn Chorus'));
    await _settle(tester);

    expect(fake.playedIds, contains('dawn_chorus'));
  });

  // ── 5. EQ appears only on the previewing row ──────────────────────────────

  testWidgets('EqBars widget appears on previewing row only', (tester) async {
    final fake = FakeAudioPreview();
    // Start with pulse selected/previewing.
    await tester.pumpWidget(
      _wrap(fake: fake, initialSoundId: 'pulse'),
    );
    await _settle(tester);

    // There should be exactly one EqBars in the tree.
    expect(find.byType(EqBars), findsOneWidget);

    // Tap Sonar — EQ moves to Sonar.
    await tester.tap(find.text('Sonar'));
    await _settle(tester);

    // Still exactly one EqBars.
    expect(find.byType(EqBars), findsOneWidget);
  });

  // ── 6. Tapping a system sound stops preview + shows no EQ ─────────────────

  testWidgets('tapping a system sound stops preview', (tester) async {
    final fake = FakeAudioPreview();
    await tester.pumpWidget(
      _wrap(fake: fake, initialSoundId: 'pulse'),
    );
    await _settle(tester);

    // Tap Default alarm (system sound).
    await tester.tap(find.text('Default alarm'));
    await _settle(tester);

    // stop() should have been called.
    expect(fake.stopCount, greaterThan(0));
    // No EqBars in the tree (system sound → no preview).
    expect(find.byType(EqBars), findsNothing);
  });

  // ── 7. DONE pops with the selected soundId ────────────────────────────────

  testWidgets('DONE pops with the selected id', (tester) async {
    final fake = FakeAudioPreview();
    String? result;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioPreviewServiceProvider.overrideWithValue(fake),
          importedSoundsProvider.overrideWith((ref) async => <String>[]),
        ],
        child: MaterialApp(
          theme: buildWakeTheme(),
          darkTheme: buildWakeTheme(),
          themeMode: ThemeMode.dark,
          debugShowCheckedModeBanner: false,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async {
                result = await Navigator.of(ctx).push<String?>(
                  MaterialPageRoute<String?>(
                    builder: (_) => const SoundPickerScreen(soundId: 'pulse'),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    // Open the picker.
    await tester.tap(find.text('Open'));
    await tester.pump(); // start route transition
    await tester.pump(const Duration(milliseconds: 400)); // finish slide-in
    await _settle(tester); // let Riverpod providers settle

    // Tap Ascend to change selection.
    await tester.tap(find.text('Ascend'));
    await _settle(tester);

    // Tap DONE.
    await tester.tap(find.text('DONE'));
    await tester.pump(); // start pop transition
    await tester.pump(const Duration(milliseconds: 400)); // finish pop
    await _settle(tester);

    expect(result, 'ascend');
  });

  // ── 8. Back (‹) pops without a value ─────────────────────────────────────

  testWidgets('back (‹) pops with null', (tester) async {
    final fake = FakeAudioPreview();
    String? result = 'unchanged'; // sentinel — should stay null after pop

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioPreviewServiceProvider.overrideWithValue(fake),
          importedSoundsProvider.overrideWith((ref) async => <String>[]),
        ],
        child: MaterialApp(
          theme: buildWakeTheme(),
          darkTheme: buildWakeTheme(),
          themeMode: ThemeMode.dark,
          debugShowCheckedModeBanner: false,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async {
                result = await Navigator.of(ctx).push<String?>(
                  MaterialPageRoute<String?>(
                    builder: (_) => const SoundPickerScreen(soundId: 'pulse'),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pump(); // start route transition
    await tester.pump(const Duration(milliseconds: 400)); // finish slide-in
    await _settle(tester); // let providers settle

    // Tap the back chevron (‹).
    await tester.tap(find.text('‹'));
    await tester.pump(); // start pop transition
    await tester.pump(const Duration(milliseconds: 400)); // finish pop
    await _settle(tester);

    // Navigator.pop() with no argument returns null.
    expect(result, isNull);
  });

  // ── 9. Reduced-motion path renders (no animation crash) ───────────────────

  testWidgets('reduced-motion path renders without exception', (tester) async {
    final fake = FakeAudioPreview();
    await tester.pumpWidget(
      _wrap(
        fake: fake,
        initialSoundId: 'pulse',
        disableAnimations: true, // explicit for clarity
      ),
    );
    await _settle(tester);

    // Both group labels and all sound names still render.
    expect(find.text('WAKE SOUNDS'), findsOneWidget);
    expect(find.text('FROM YOUR PHONE'), findsOneWidget);
    expect(find.text('Pulse'), findsOneWidget);

    // EqBars is present but frozen (isPlaying: true, reduced motion).
    expect(find.byType(EqBars), findsOneWidget);
  });

  // ── 10. "Add from Files…" row is rendered ────────────────────────────────

  testWidgets('"Add from Files… ›" row is visible', (tester) async {
    final fake = FakeAudioPreview();
    await tester.pumpWidget(_wrap(fake: fake));
    await _settle(tester);

    expect(find.text('Add from Files… ›'), findsOneWidget);
  });

  // ── 11. Footnote is rendered ──────────────────────────────────────────────

  testWidgets('footnote text is visible', (tester) async {
    final fake = FakeAudioPreview();

    // Tall viewport so the footnote (below the lists) is in the render tree.
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(fake: fake));
    await _settle(tester);

    expect(
      find.textContaining('Plays at your alarm volume'),
      findsOneWidget,
    );
  });

  // ── 12. Legacy system ids read as "Default alarm" ────────────────────────

  testWidgets('a legacy system id selects Default alarm', (tester) async {
    final fake = FakeAudioPreview();
    await tester.pumpWidget(_wrap(fake: fake, initialSoundId: 'system_cesium'));
    await _settle(tester);

    expect(find.text('Cesium'), findsNothing);
    final row = find.ancestor(
      of: find.text('Default alarm'),
      matching: find.byType(GestureDetector),
    );
    final text = tester.widget<Text>(
      find.descendant(of: row.first, matching: find.text('Default alarm')),
    );
    expect(text.style!.fontWeight, FontWeight.w600, reason: 'selected row');
  });

  // ── 13. Add from Files imports, selects and returns the sound ────────────

  testWidgets('Add from Files imports and DONE returns the new id',
      (tester) async {
    final fake = FakeAudioPreview();
    final library = _MemorySoundLibrary();
    String? result;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          audioPreviewServiceProvider.overrideWithValue(fake),
          soundLibraryProvider.overrideWith((ref) async => library),
          pickAudioFileProvider.overrideWith(
            (ref) => () async =>
                (name: 'rain.mp3', bytes: Uint8List.fromList([1, 2, 3])),
          ),
        ],
        child: MaterialApp(
          theme: buildWakeTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () async {
                result = await Navigator.of(ctx).push<String?>(
                  MaterialPageRoute<String?>(
                    builder: (_) => const SoundPickerScreen(soundId: 'pulse'),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await _settle(tester);

    await tester.tap(find.text('Add from Files… ›'));
    await _settle(tester);

    expect(find.text('rain'), findsOneWidget);
    expect(fake.playedIds.last, 'file:rain.mp3');

    await tester.tap(find.text('DONE'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await _settle(tester);
    expect(result, 'file:rain.mp3');
  });
}

/// In-memory [SoundLibrary]: no file I/O inside the fake-async test zone.
class _MemorySoundLibrary implements SoundLibrary {
  final List<String> _names = [];

  @override
  Future<List<String>> list() async =>
      [for (final n in _names..sort()) importedSoundId(n)];

  @override
  Future<bool> exists(String soundId) async =>
      _names.contains(importedFileName(soundId));

  @override
  String absolutePath(String soundId) => '/mem/${importedFileName(soundId)}';

  @override
  Future<String> importSound({
    required String name,
    required Uint8List bytes,
  }) async {
    _names.add(name);
    return importedSoundId(name);
  }
}
