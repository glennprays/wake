/// GeneratorField — bordered tappable field with a micro-label.
///
/// Used in the GENERATE section of the Group Editor for START / EVERY / COUNT.
///
/// Dimensions: height 50 px · radius8 · border12 border.
/// Micro-label: General Sans 600, 10 px, .04 em tracking, dormant color.
/// Value text: Clash Display 600, 16 px, tabular figures.
library;

import 'package:flutter/material.dart';
import 'package:wake/theme/tokens.dart' as tok;

/// A tappable display field with a small label above it.
///
/// The field itself is read-only; [onTap] opens the appropriate
/// picker (time picker for START, number dialog for EVERY / COUNT).
class GeneratorField extends StatelessWidget {
  const GeneratorField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });

  /// The uppercase micro-label shown above the field (e.g. 'START').
  final String label;

  /// The current value string shown inside the field (e.g. '06:00').
  final String value;

  /// Called when the user taps the field.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Micro-label: .04 em tracking
        Text(
          label.toUpperCase(),
          style: TextStyle(
            fontFamily: 'GeneralSans',
            fontWeight: FontWeight.w600,
            fontSize: 10,
            color: tok.dormant,
            letterSpacing: 10 * tok.lsFieldMicro,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 6),
        // Field body
        GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            height: 50,
            decoration: BoxDecoration(
              border: Border.all(color: tok.border12, width: 1),
              borderRadius: BorderRadius.circular(tok.radius8),
            ),
            alignment: Alignment.center,
            child: Text(
              value,
              style: TextStyle(
                fontFamily: 'ClashDisplay',
                fontWeight: FontWeight.w600,
                fontSize: 16,
                color: tok.text,
                fontFeatures: tok.tabularFigures,
                height: 1.0,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
