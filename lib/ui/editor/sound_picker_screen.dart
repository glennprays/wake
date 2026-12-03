/// SoundPickerScreen — full-screen radio list for selecting a wake tone.
///
/// Design source: DESIGN_BRIEF §5 "Sound picker (full-screen page)".
///
/// Layout: header `‹ / Sound / DONE` • WAKE SOUNDS group (6 bundled tones) •
/// FROM YOUR PHONE group (Default alarm, imported files, "Add from Files… ›")
/// • footnote.
///
/// Behaviour:
/// - Tapping a row: updates [_selectedId] and starts a looping audio preview
///   via [audioPreviewServiceProvider] (bundled and imported sounds; the
///   device default tone selects without preview).
/// - "Add from Files…": picks an audio file, copies it into the sound library,
///   then selects and previews it. A refused file shows a snack bar.
/// - DONE: pops with [_selectedId] so [EditorScreen] can call
///   [GroupEditorController.setSoundId].
/// - Back (‹): pops without a value; Editor keeps its current soundId.
/// - Reduced motion: equalizer bars freeze at mid height; no playback
///   animation regardless of playback state.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wake/services/sound_catalog.dart';
import 'package:wake/services/sound_library.dart';
import 'package:wake/state/audio_preview_provider.dart';
import 'package:wake/state/sound_library_provider.dart';
import 'package:wake/theme/tokens.dart' as tok;
import 'package:wake/ui/widgets/eq_bars.dart';
import 'package:wake/ui/widgets/section_label.dart';

/// Whether [id] has audio the preview can play.
bool _previewable(String id) => isBundledSound(id) || isImportedSound(id);

// ─── Screen ───────────────────────────────────────────────────────────────────

/// Full-screen sound picker.
///
/// Push onto the navigator and await the result:
/// ```dart
/// final id = await Navigator.of(context).push<String?>(
///   MaterialPageRoute(builder: (_) => SoundPickerScreen(soundId: current)),
/// );
/// if (id != null) controller.setSoundId(id);
/// ```
class SoundPickerScreen extends ConsumerStatefulWidget {
  const SoundPickerScreen({super.key, required this.soundId});

  /// The sound currently selected in the editor (the initial selection).
  final String soundId;

  @override
  ConsumerState<SoundPickerScreen> createState() => _SoundPickerScreenState();
}

class _SoundPickerScreenState extends ConsumerState<SoundPickerScreen> {
  late String _selectedId;
  String? _previewingId;

  /// Ensures the auto-preview callback is scheduled only once.
  bool _autoPreviewScheduled = false;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.soundId;
    // Pre-set the eq indicator for the initial selection if it can play.
    if (_previewable(_selectedId)) {
      _previewingId = _selectedId;
    }
  }

  // ─── Actions ────────────────────────────────────────────────────────────────

  void _onRowTap(String soundId) {
    final service = ref.read(audioPreviewServiceProvider);
    setState(() {
      _selectedId = soundId;
      _previewingId = _previewable(soundId) ? soundId : null;
    });
    if (_previewable(soundId)) {
      service.play(soundId);
    } else {
      service.stop();
    }
  }

  Future<void> _addFromFiles() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final picked = await ref.read(pickAudioFileProvider)();
      if (picked == null) return;
      final library = await ref.read(soundLibraryProvider.future);
      final id = await library.importSound(
        name: picked.name,
        bytes: picked.bytes,
      );
      ref.invalidate(importedSoundsProvider);
      if (mounted) _onRowTap(id);
    } on SoundImportException catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(e.message), behavior: SnackBarBehavior.floating),
      );
    }
  }

  void _done() {
    ref.read(audioPreviewServiceProvider).stop();
    if (mounted) Navigator.of(context).pop(_selectedId);
  }

  void _back() {
    ref.read(audioPreviewServiceProvider).stop();
    if (mounted) Navigator.of(context).pop();
  }

  // ─── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // ref.watch keeps the autoDispose provider alive while this screen is open.
    ref.watch(audioPreviewServiceProvider);
    final imported = ref.watch(importedSoundsProvider).value ?? const [];

    // Auto-start preview for the initial selection on the first frame.
    if (!_autoPreviewScheduled && _previewingId != null) {
      _autoPreviewScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(audioPreviewServiceProvider).play(_previewingId!);
      });
    }

    return Scaffold(
      backgroundColor: tok.bgNight,
      appBar: _buildAppBar(),
      body: _buildBody(context, imported),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: tok.bgNight,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      automaticallyImplyLeading: false,
      leading: IconButton(
        icon: const Text(
          '‹',
          style: TextStyle(
            fontFamily: 'GeneralSans',
            fontSize: 22,
            color: tok.label,
            height: 1.0,
          ),
        ),
        onPressed: _back,
      ),
      title: Text('Sound', style: tok.titleStyle(size: 16)),
      actions: [
        TextButton(
          onPressed: _done,
          child: Text(
            'DONE',
            style: tok.buttonStyle(size: 13).copyWith(
              color: tok.text,
              letterSpacing: 13 * tok.lsButton,
            ),
          ),
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  Widget _buildBody(BuildContext context, List<String> imported) {
    // Anything neither bundled nor imported (incl. legacy system_* ids) plays
    // the device default tone, so it shows as "Default alarm".
    final defaultSelected =
        !isBundledSound(_selectedId) && !imported.contains(_selectedId);
    final phoneRows = <(String, String, bool)>[
      (systemDefaultSoundId, 'Default alarm', defaultSelected),
      for (final id in imported) (id, soundLabel(id), _selectedId == id),
    ];
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── WAKE SOUNDS section ─────────────────────────────────────────
          const Divider(color: tok.border08, height: 1, thickness: 1),
          const SizedBox(height: 16),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: SectionLabel('Wake sounds'),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < bundledSounds.length; i++) ...[
            _SoundRow(
              soundId: bundledSounds[i].$1,
              displayName: bundledSounds[i].$2,
              isSelected: _selectedId == bundledSounds[i].$1,
              isPreviewing: _previewingId == bundledSounds[i].$1,
              onTap: () => _onRowTap(bundledSounds[i].$1),
            ),
            if (i < bundledSounds.length - 1)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 18),
                child: Divider(color: tok.border06, height: 1, thickness: 1),
              ),
          ],

          // ── FROM YOUR PHONE section ─────────────────────────────────────
          const SizedBox(height: 24),
          const Divider(color: tok.border08, height: 1, thickness: 1),
          const SizedBox(height: 16),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: SectionLabel('From your phone'),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < phoneRows.length; i++) ...[
            _SoundRow(
              soundId: phoneRows[i].$1,
              displayName: phoneRows[i].$2,
              isSelected: phoneRows[i].$3,
              isPreviewing: _previewingId == phoneRows[i].$1,
              onTap: () => _onRowTap(phoneRows[i].$1),
            ),
            if (i < phoneRows.length - 1)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 18),
                child: Divider(color: tok.border06, height: 1, thickness: 1),
              ),
          ],
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: Divider(color: tok.border06, height: 1, thickness: 1),
          ),
          _AddFromFilesRow(onTap: _addFromFiles),

          // ── Footnote ────────────────────────────────────────────────────
          const SizedBox(height: 24),
          const Divider(color: tok.border08, height: 1, thickness: 1),
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 14, 18, 24),
            child: Text(
              'Plays at your alarm volume and gets louder over the first '
              'few seconds.',
              style: TextStyle(
                fontFamily: 'GeneralSans',
                fontWeight: FontWeight.w400,
                fontSize: 11,
                color: tok.dormant,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Sound row ────────────────────────────────────────────────────────────────

/// A single radio-list row: circle · name · trailing.
///
/// Design spec (DESIGN_BRIEF §6 "Radio row"):
/// - Circle 18×18: selected = white fill + dark inner dot; unselected = 1.5 px
///   `border22` ring.
/// - Name: selected = `tok.text` weight 600; unselected = `tok.label` weight 400.
/// - Trailing: idle = `▸` in `tok.dormant`; playing = [EqBars].
class _SoundRow extends StatelessWidget {
  const _SoundRow({
    required this.soundId,
    required this.displayName,
    required this.isSelected,
    required this.isPreviewing,
    required this.onTap,
  });

  final String soundId;
  final String displayName;
  final bool isSelected;
  final bool isPreviewing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        child: Row(
          children: [
            // ── Radio circle ──────────────────────────────────────────────
            _RadioCircle(isSelected: isSelected),
            const SizedBox(width: 14),

            // ── Sound name ────────────────────────────────────────────────
            Expanded(
              child: Text(
                displayName,
                style: TextStyle(
                  fontFamily: 'GeneralSans',
                  fontFamilyFallback: const ['-apple-system', 'system-ui', 'sans-serif'],
                  fontWeight:
                      isSelected ? FontWeight.w600 : FontWeight.w400,
                  fontSize: 15,
                  color: isSelected ? tok.text : tok.label,
                  height: 1.3,
                ),
              ),
            ),

            // ── Trailing: eq bars or play chevron ─────────────────────────
            if (isPreviewing)
              const EqBars(isPlaying: true)
            else
              Text(
                '▸',
                style: TextStyle(
                  fontFamily: 'GeneralSans',
                  fontSize: 13,
                  color: tok.dormant,
                  height: 1.0,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─── Radio circle ─────────────────────────────────────────────────────────────

class _RadioCircle extends StatelessWidget {
  const _RadioCircle({required this.isSelected});

  final bool isSelected;

  static const double _kSize = 18.0;
  static const double _kDot = 7.0;

  @override
  Widget build(BuildContext context) {
    if (isSelected) {
      return Container(
        width: _kSize,
        height: _kSize,
        decoration: const BoxDecoration(
          color: tok.accent, // white fill
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Container(
          width: _kDot,
          height: _kDot,
          decoration: const BoxDecoration(
            color: tok.bgNight, // dark inner dot
            shape: BoxShape.circle,
          ),
        ),
      );
    } else {
      return Container(
        width: _kSize,
        height: _kSize,
        decoration: BoxDecoration(
          color: Colors.transparent,
          shape: BoxShape.circle,
          border: Border.all(
            color: tok.border22, // 1.5 px rgba(255,255,255,.22)
            width: 1.5,
          ),
        ),
      );
    }
  }
}

// ─── Add from Files row ───────────────────────────────────────────────────────

/// Opens the system file picker to import an audio file.
class _AddFromFilesRow extends StatelessWidget {
  const _AddFromFilesRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        child: Text(
          'Add from Files… ›',
          style: TextStyle(
            fontFamily: 'GeneralSans',
            fontFamilyFallback: const ['-apple-system', 'system-ui', 'sans-serif'],
            fontWeight: FontWeight.w400,
            fontSize: 15,
            color: tok.label,
            height: 1.3,
          ),
        ),
      ),
    );
  }
}
