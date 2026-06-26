/// SectionLabel — uppercase eyebrow used above every editor section.
///
/// Uses the `.14em` tracking defined by [tok.lsSectionHeader], dormant color,
/// General Sans 600 at 11 px — exactly matching the DESIGN_BRIEF §2 spec for
/// "section headers (GENERATE / SEQUENCE / REPEAT / WHEN IT RINGS)".
library;

import 'package:flutter/material.dart';
import 'package:wake/theme/tokens.dart' as tok;

/// A short all-caps section eyebrow.
///
/// Pass the label in any case; it is forced to uppercase here.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: tok.sectionHeader(),
    );
  }
}
