import 'package:flutter/material.dart';

import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../money/ui/money_common.dart';
import '../data/project_providers.dart';

/// The Ongoing / Delivered / Overdue chip (audit fix #13). Overdue is the
/// only state in colour (negative: late); Delivered is inverted ink so
/// finished work reads as finished without a colour.
class ProjectStateChip extends StatelessWidget {
  const ProjectStateChip({super.key, required this.state});

  final ProjectState state;

  @override
  Widget build(BuildContext context) => switch (state) {
    ProjectState.ongoing => const StatusChip(label: 'Ongoing'),
    ProjectState.overdue => StatusChip(
      label: 'Overdue',
      color: context.palette.negative,
    ),
    ProjectState.delivered => const StatusChip(
      label: 'Delivered',
      icon: AppIcons.check,
      inverted: true,
    ),
  };
}
