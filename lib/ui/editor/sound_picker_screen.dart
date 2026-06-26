/// SoundPickerScreen — placeholder.
///
/// The full sound picker (WAKE SOUNDS / FROM YOUR PHONE radio lists, live
/// equalizer bars, volume footnote) is a later task. This screen holds the
/// navigation contract so [EditorScreen] can route to it without
/// future-breaking changes.
///
/// Header grammar: `‹ / Sound / DONE` — matches the DESIGN_BRIEF §5 spec.
library;

import 'package:flutter/material.dart';
import 'package:wake/theme/tokens.dart' as tok;

/// Placeholder sound-picker screen.
///
/// Returns [soundId] unchanged when the user taps DONE.
class SoundPickerScreen extends StatelessWidget {
  const SoundPickerScreen({super.key, required this.soundId});

  /// The current sound identifier shown while this screen is open.
  final String soundId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: tok.bgNight,
      appBar: AppBar(
        backgroundColor: tok.bgNight,
        elevation: 0,
        scrolledUnderElevation: 0,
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
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text('Sound', style: tok.titleStyle(size: 16)),
        centerTitle: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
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
      ),
      body: Center(
        child: Text(
          'Sound picker — coming in a later task',
          style: tok.bodyStyle(),
        ),
      ),
    );
  }
}
