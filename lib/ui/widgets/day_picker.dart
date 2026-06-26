/// DayPicker — 7-day circle row with weekday/weekend separator.
///
/// Implements the DESIGN_BRIEF §6 day-picker grammar:
///   Selected  = white fill (38×38 circle) + dark label.
///   Unselected= transparent + 1.5 px border14 + dormant label.
///   Separator = 7×7 `tok.weekendSep` dot between Friday and Saturday.
///
/// Days with the same letter (T for Tue/Thu, S for Sat/Sun) are distinguished
/// solely by position. No numbering, no color — only brightness.
library;

import 'package:flutter/material.dart';
import 'package:wake/models/alarm_models.dart';
import 'package:wake/theme/tokens.dart' as tok;

/// Horizontal 7-day selector following the DESIGN_BRIEF §6 grammar.
class DayPicker extends StatelessWidget {
  const DayPicker({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  /// The set of currently selected days.
  final Set<Weekday> selected;

  /// Called with the new set whenever a day is toggled.
  final ValueChanged<Set<Weekday>> onChanged;

  // Ordered (Mon→Sun) day definitions: (model enum, display letter).
  static const _days = [
    (Weekday.monday, 'M'),
    (Weekday.tuesday, 'T'),
    (Weekday.wednesday, 'W'),
    (Weekday.thursday, 'T'),
    (Weekday.friday, 'F'),
    (Weekday.saturday, 'S'),
    (Weekday.sunday, 'S'),
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // ── Weekdays Mon–Fri ─────────────────────────────────────────────
        for (var i = 0; i < 5; i++) ...[
          _DayCircle(
            label: _days[i].$2,
            isSelected: selected.contains(_days[i].$1),
            onTap: () => _toggle(_days[i].$1),
          ),
          if (i < 4) const SizedBox(width: 6),
        ],

        // ── Separator dot ────────────────────────────────────────────────
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8),
          child: _SeparatorDot(),
        ),

        // ── Weekend Sat–Sun ───────────────────────────────────────────────
        _DayCircle(
          label: _days[5].$2,
          isSelected: selected.contains(_days[5].$1),
          onTap: () => _toggle(_days[5].$1),
        ),
        const SizedBox(width: 6),
        _DayCircle(
          label: _days[6].$2,
          isSelected: selected.contains(_days[6].$1),
          onTap: () => _toggle(_days[6].$1),
        ),
      ],
    );
  }

  void _toggle(Weekday day) {
    final next = Set<Weekday>.from(selected);
    if (next.contains(day)) {
      next.remove(day);
    } else {
      next.add(day);
    }
    onChanged(next);
  }
}

// ─── Day circle ───────────────────────────────────────────────────────────────

class _DayCircle extends StatelessWidget {
  const _DayCircle({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: tok.dayCircleSize,
        height: tok.dayCircleSize,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isSelected ? tok.accent : Colors.transparent,
          border: isSelected
              ? null
              : Border.all(color: tok.border14, width: 1.5),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'GeneralSans',
            fontWeight: FontWeight.w600,
            fontSize: 13,
            color: isSelected ? tok.bgNight : tok.dormant,
            height: 1.0,
          ),
        ),
      ),
    );
  }
}

// ─── Separator dot ────────────────────────────────────────────────────────────

class _SeparatorDot extends StatelessWidget {
  const _SeparatorDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 7,
      height: 7,
      decoration: const BoxDecoration(
        color: tok.weekendSep,
        shape: BoxShape.circle,
      ),
    );
  }
}
