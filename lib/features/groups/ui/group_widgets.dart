import 'package:flutter/material.dart';

import '../../../core/currency.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../data/database.dart';

/// Hero scope shared by the list tile and the detail header.
const kGroupsHeroScope = 'groups';

String initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty);
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

/// A round initials badge. [size] must match on both ends of a Hero flight.
class GroupAvatar extends StatelessWidget {
  const GroupAvatar({super.key, required this.name, this.size = 44});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: p.accentSoft, shape: BoxShape.circle),
      child: Text(
        initialsOf(name),
        style: AppTextStyles.metric.copyWith(color: p.onAccentSoft),
      ),
    );
  }
}

/// "Ali, Sara and 3 others".
String membersSemantics(List<String> names) {
  if (names.isEmpty) return 'No members';
  if (names.length == 1) return names.first;
  if (names.length == 2) return '${names[0]} and ${names[1]}';
  if (names.length == 3) return '${names[0]}, ${names[1]} and ${names[2]}';
  final others = names.length - 2;
  return '${names[0]}, ${names[1]} and $others others';
}

/// Overlapping member initials, at most [max] shown plus a "+N" chip.
class AvatarStack extends StatelessWidget {
  const AvatarStack({super.key, required this.names, this.max = 4});

  final List<String> names;
  final int max;

  static const double _size = 24;
  static const double _step = 16;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final shown = names.take(max).toList();
    final extra = names.length - shown.length;
    final count = shown.length + (extra > 0 ? 1 : 0);
    if (count == 0) return const SizedBox.shrink();

    Widget bubble(String label, Color bg, Color fg) => Container(
          width: _size,
          height: _size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            shape: BoxShape.circle,
            border: Border.all(color: p.bgCard, width: 2),
          ),
          child: Text(label,
              style: AppTextStyles.micro
                  .copyWith(color: fg, fontWeight: FontWeight.w700)),
        );

    return Semantics(
      label: membersSemantics(names),
      excludeSemantics: true,
      child: SizedBox(
        width: _size + _step * (count - 1),
        height: _size,
        child: Stack(
          children: [
            for (var i = 0; i < shown.length; i++)
              Positioned(
                left: i * _step,
                child: bubble(shown[i].trim().isEmpty ? '?' : shown[i][0].toUpperCase(),
                    p.accentSoft, p.onAccentSoft),
              ),
            if (extra > 0)
              Positioned(
                left: shown.length * _step,
                child: bubble('+$extra', p.bgRaised, p.label),
              ),
          ],
        ),
      ),
    );
  }
}

/// "You're owed Rs 800" / "You owe Rs 200" / "Settled up".
///
/// Colour is never the only signal: every state has an icon and a word.
class PositionLine extends StatelessWidget {
  const PositionLine({
    super.key,
    required this.net,
    required this.currency,
    this.style,
    this.short = false,
  });

  /// Positive = owed to me. Null = unknown yet.
  final int? net;
  final CurrencyOption currency;
  final TextStyle? style;

  /// "Owed Rs 800" instead of "You're owed Rs 800" for tight tiles.
  final bool short;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final n = net;
    final base = (style ?? AppTextStyles.caption)
        .copyWith(fontWeight: FontWeight.w600);
    final IconData icon;
    final Color color;
    final String text;
    if (n == null) {
      icon = AppIcons.sync;
      color = p.labelSecondary;
      text = 'Syncing…';
    } else if (n > 0) {
      icon = AppIcons.owedToYou;
      color = p.accentContent;
      text = short
          ? 'Owed ${formatMoney(n, currency)}'
          : "You're owed ${formatMoney(n, currency)}";
    } else if (n < 0) {
      icon = AppIcons.youOwe;
      color = p.dangerContent;
      text = short
          ? 'Owe ${formatMoney(-n, currency)}'
          : 'You owe ${formatMoney(-n, currency)}';
    } else {
      icon = AppIcons.checkCircleOutline;
      color = p.labelSecondary;
      text = 'Settled up';
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: AppIconSize.xs, color: color),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: base.copyWith(color: color)),
        ),
      ],
    );
  }
}

/// Display name for a member id in a group ("You" for me).
String nameOf(
  String memberId,
  Map<String, GroupMemberRow> members, {
  String? me,
}) {
  if (memberId == me) return 'You';
  return members[memberId]?.displayName ?? 'Someone';
}
