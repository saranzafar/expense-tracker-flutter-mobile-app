import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import 'search_expand.dart';

/// The search affordance. Owns a [GlobalKey] and hands its on-screen rect to
/// [onTap] so the expansion can start from exactly where it sits.
///
/// [chip] renders the `ProfileChip` recipe for the Home header (40dp target
/// around a 36dp circle, surface fill, hairline border); otherwise a standard
/// AppBar [IconButton], which gets a 48dp target for free.
class SearchIconButton extends StatefulWidget {
  const SearchIconButton({
    super.key,
    required this.onTap,
    this.chip = false,
  });

  final void Function(Rect origin) onTap;
  final bool chip;

  @override
  State<SearchIconButton> createState() => _SearchIconButtonState();
}

class _SearchIconButtonState extends State<SearchIconButton> {
  // Held in state, not derived from the widget: `GlobalObjectKey(this)` was a
  // new key every time the parent rebuilt (its `onTap` closure makes the
  // widget non-const), which tore down and remounted this subtree each time.
  final _key = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final key = _key;
    final onTap = widget.onTap;

    void handle() {
      final rect = globalRectOf(key);
      if (rect != null) onTap(rect);
    }

    if (!widget.chip) {
      return IconButton(
        key: key,
        tooltip: 'Search',
        icon: const Icon(Icons.search_rounded),
        onPressed: handle,
      );
    }

    return Semantics(
      button: true,
      label: 'Search',
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: handle,
          child: SizedBox(
            key: key,
            height: 40,
            width: 40,
            child: Center(
              child: Container(
                height: 36,
                width: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.surface,
                  border: Border.all(color: context.hairline),
                ),
                child: Icon(Icons.search_rounded,
                    size: 18, color: context.ink),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
