/// Bottom action sheet (DESIGN_BRIEF §6 "Bottom sheet"): `surface` sheet with
/// 16 px top corners, a 36×4 grabber and a `.5` scrim; one text row per action.
library;

import 'package:flutter/material.dart';
import 'package:wake/theme/tokens.dart' as tok;

/// Shows a sheet titled [title] with one row per action. Tapping a row closes
/// the sheet, then runs its `onTap`.
Future<void> showActionSheet(
  BuildContext context, {
  required String title,
  required List<({String label, VoidCallback onTap})> actions,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: tok.surface,
    barrierColor: tok.scrimSheet,
    elevation: 0,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(tok.radius16)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: tok.border20,
                  borderRadius: BorderRadius.circular(tok.radius2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(title, style: tok.titleStyle(size: 16)),
            const SizedBox(height: 8),
            for (var i = 0; i < actions.length; i++) ...[
              if (i > 0)
                const Divider(color: tok.border06, height: 1, thickness: 1),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  actions[i].onTap();
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  child: Text(
                    actions[i].label,
                    style: tok.bodyStyle(size: 15, color: tok.text),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
