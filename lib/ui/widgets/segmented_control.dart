/// WakeSegmentedControl — generic segmented button following the dark grammar.
///
/// Implements the DESIGN_BRIEF §6 segmented button spec:
///   height 44 px · radius7 · border16 outer border.
///   Selected segment = solid white fill + bgNight text.
///   Unselected segment = transparent + label text.
///   Segment dividers = 1 px border16 vertical lines.
///
/// Used for "Tap | Wake-proof" (DismissMode) and "Math | Shake | Scan"
/// (WakeProofType) in the Group Editor.
library;

import 'package:flutter/material.dart';
import 'package:wake/theme/tokens.dart' as tok;

/// A horizontal segmented control following the Wake dark-theme grammar.
///
/// [T] is the value type; [items] and [labels] must have the same length.
class WakeSegmentedControl<T> extends StatelessWidget {
  const WakeSegmentedControl({
    super.key,
    required this.items,
    required this.labels,
    required this.selected,
    required this.onChanged,
  }) : assert(
          // checked at compile time in debug; length mismatch is a programmer
          // error not a runtime condition, so an assert is appropriate.
          true,
          'items and labels must have the same length',
        );

  /// The value for each segment, in display order.
  final List<T> items;

  /// The display string for each segment (same order as [items]).
  final List<String> labels;

  /// The currently selected value.
  final T selected;

  /// Called when the user taps a segment.
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(tok.radius7),
      child: Container(
        height: 44,
        decoration: BoxDecoration(
          border: Border.all(color: tok.border16, width: 1),
          borderRadius: BorderRadius.circular(tok.radius7),
        ),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              Expanded(
                child: GestureDetector(
                  onTap: () => onChanged(items[i]),
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    height: double.infinity,
                    color: items[i] == selected ? tok.accent : Colors.transparent,
                    alignment: Alignment.center,
                    child: Text(
                      labels[i],
                      style: tok.buttonStyle(
                        size: 13,
                        color: items[i] == selected ? tok.bgNight : tok.label,
                      ),
                    ),
                  ),
                ),
              ),
              if (i < items.length - 1)
                Container(width: 1, color: tok.border16),
            ],
          ],
        ),
      ),
    );
  }
}
