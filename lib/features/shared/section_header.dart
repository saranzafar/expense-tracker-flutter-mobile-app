import 'package:flutter/material.dart';

import '../../core/theme.dart';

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
    return Semantics(
      header: true,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.sectionHeader.copyWith(color: p.labelSecondary),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
