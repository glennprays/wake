/// Shared permission-row component for the onboarding screen.
///
/// Renders a single numbered permission entry: a large step-number glyph on
/// the left, a title + description stacked in the center, and an "Allow"
/// outline button (or "Granted ✓" text) on the right.
///
/// Design tokens (DESIGN_BRIEF §5–6):
///   - Step number: Clash Display 600, 32 px.
///     Granted → [tok.accent] (#FFFFFF); not-granted → [tok.dormant] (#6B6B6E).
///   - Title: General Sans 600, 15 px, [tok.text].
///   - Description: General Sans 400, 13 px, [tok.dormant].
///   - Allow button: transparent + [tok.border50] border, [tok.radius8], 13 px.
///   - Granted ✓: General Sans 600, 13 px, [tok.label].
///
/// The "✓" glyph is the only non-ASCII character permitted by the design voice
/// (DESIGN_BRIEF §7: no emoji; §5 literally writes "Granted ✓").
library;

import 'package:flutter/material.dart';
import 'package:wake/services/permissions_gate.dart';
import 'package:wake/theme/tokens.dart' as tok;

/// One numbered permission row.
///
/// [step] — 1-based index; [title] — short permission name; [description] —
/// one-line rationale; [status] — drives color + button state; [onAllow] —
/// called when the Allow button is tapped.
class PermissionRow extends StatelessWidget {
  const PermissionRow({
    super.key,
    required this.step,
    required this.title,
    required this.description,
    required this.status,
    required this.onAllow,
  });

  final int step;
  final String title;
  final String description;
  final PermissionStatus status;
  final VoidCallback onAllow;

  bool get _isGranted => status == PermissionStatus.granted;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // ── Step number ──────────────────────────────────────────────
          SizedBox(
            width: 32,
            child: Text(
              step.toString(),
              style: tok.heading(
                color: _isGranted ? tok.accent : tok.dormant,
              ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(width: 16),
          // ── Title + description ──────────────────────────────────────
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: tok.titleStyle(size: 15)),
                const SizedBox(height: 3),
                Text(description, style: tok.bodyStyle(size: 13)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // ── Allow / Granted ──────────────────────────────────────────
          if (_isGranted)
            Text(
              'Granted ✓',
              style: tok.buttonStyle(size: 13, color: tok.label),
            )
          else
            _AllowButton(onAllow: onAllow),
        ],
      ),
    );
  }
}

/// The "Allow" outline button.
///
/// Secondary outline grammar (DESIGN_BRIEF §6): transparent fill +
/// [tok.border50] border + [tok.radius8] corners.
class _AllowButton extends StatelessWidget {
  const _AllowButton({required this.onAllow});

  final VoidCallback onAllow;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onAllow,
      style: OutlinedButton.styleFrom(
        foregroundColor: tok.text,
        backgroundColor: Colors.transparent,
        side: const BorderSide(color: tok.border50, width: 1),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tok.radius8),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: tok.buttonStyle(size: 13),
        elevation: 0,
        shadowColor: Colors.transparent,
      ),
      child: const Text('Allow'),
    );
  }
}
