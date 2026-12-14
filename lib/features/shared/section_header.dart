import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../cat/ui/cat_perch.dart';

/// The label above a section, with an optional trailing action (e.g. a
/// "See all" button). One place so every section header matches.
///
/// r3: sentence case in the sectionHeader style (13/600, labelSecondary). The
/// old uppercase overline read as shouting next to a grouped list.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.label, {super.key, this.trailing});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // The header flag wraps the label only, and both halves are their own
    // semantics nodes. A non-container Semantics here let the label and a
    // trailing "See all" link bubble up into whatever node holds the whole
    // section, so TalkBack read the section as one button and activating it
    // tapped the section's centre (a row) instead of the link.
    return Row(
      children: [
        Expanded(
          child: Semantics(
            container: true,
            header: true,
            // Align shrinks the keep-out to the text, not the whole row.
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: CatPerch.keepOut(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.sectionHeader.copyWith(
                    color: p.labelSecondary,
                  ),
                ),
              ),
            ),
          ),
        ),
        if (trailing != null)
          Semantics(container: true, child: CatPerch.keepOut(child: trailing!)),
      ],
    );
  }
}
