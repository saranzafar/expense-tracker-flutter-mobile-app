import 'package:flutter/material.dart';

import '../../core/glass.dart';
import '../../core/icons.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/widgets/tap_target.dart';
import '../cat/ui/cat_perch.dart';

/// The page frame every r3 screen uses: a large title that fades and shrinks
/// as the page scrolls while a compact title fades into the glass app bar.
///
/// Follows the CLAUDE.md glass app bar rule: `extendBodyBehindAppBar: true`
/// and the status-bar + toolbar inset moved into the scroll view (the first
/// sliver's padding) instead of a `SafeArea`, so rows pass *under* the glass
/// rather than stopping below it.
///
/// The collapse is driven by an [AnimationController] whose value is set from
/// scroll notifications (never ticked), so only the two titles repaint while
/// scrolling: no `setState` on the page, the bar or the slivers.
class LargeTitleScaffold extends StatefulWidget {
  const LargeTitleScaffold({
    super.key,
    required this.title,
    required this.slivers,
    this.subtitle,
    this.compactTitle,
    this.actions = const [],
    this.leading,
    this.showBack,
    this.backLabel,
    this.onBack,
    this.onRefresh,
    this.controller,
    this.bottomPadding = AppSpacing.navClearance,
    this.appBarBuilder,
    this.pinTopInset = false,
  });

  final String title;

  /// The page content. The large title is prepended and the bottom clearance
  /// appended; everything else is yours.
  final List<Widget> slivers;

  /// A line under the large title (Home's date and sync status). Fades with it.
  final Widget? subtitle;

  /// Text in the bar once collapsed. Defaults to [title] (Home shows a
  /// greeting large but "Home" compact).
  final String? compactTitle;

  /// Trailing controls, usually [CircleIconButton]s.
  final List<Widget> actions;

  /// Replaces the back button entirely.
  final Widget? leading;

  /// Defaults to whether the route can be popped.
  final bool? showBack;

  /// "‹ Home": names where back goes. Icon-only when null.
  final String? backLabel;
  final VoidCallback? onBack;

  /// Wraps the scroll view in a [RefreshIndicator] when set.
  final RefreshCallback? onRefresh;

  /// Pass one to scroll to top on a re-tapped tab.
  final ScrollController? controller;

  /// Clearance after the last sliver. Tab pages keep the nav-bar clearance;
  /// pushed pages (no dock) can pass something smaller.
  final double bottomPadding;

  /// Replaces the default glass bar, for a page whose bar does more than show
  /// a title (Activity's in-bar search). Receives the compact title's opacity
  /// so the replacement can fade its own title in as the large one collapses.
  /// [actions], [leading] and the back button are then the builder's job.
  final PreferredSizeWidget Function(
          BuildContext context, Animation<double> compactTitleOpacity)?
      appBarBuilder;

  /// Lays the status-bar + toolbar inset out as a pinned, transparent header
  /// instead of padding. At rest it looks the same; the difference is that
  /// pinned slivers further down (Activity's sticky day headers) then stick
  /// *below* the glass bar instead of sliding under it.
  final bool pinTopInset;

  @override
  State<LargeTitleScaffold> createState() => _LargeTitleScaffoldState();
}

class _LargeTitleScaffoldState extends State<LargeTitleScaffold>
    with SingleTickerProviderStateMixin {
  // 0 = large title fully visible, 1 = collapsed into the bar.
  late final AnimationController _collapse = AnimationController(vsync: this);

  late final Animation<double> _largeOpacity = ReverseAnimation(
    CurvedAnimation(parent: _collapse, curve: const Interval(0, 0.8)),
  );
  late final Animation<double> _largeScale =
      Tween<double>(begin: 1, end: 0.96).animate(_collapse);
  late final Animation<double> _compactOpacity =
      CurvedAnimation(parent: _collapse, curve: const Interval(0.7, 1));

  /// Scroll distance over which the large title collapses; roughly one line
  /// of it, so the compact title arrives as the large one slides under the bar.
  double _extent = 1;

  @override
  void dispose() {
    _collapse.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
      final v = (n.metrics.pixels / _extent).clamp(0.0, 1.0);
      if (v != _collapse.value) _collapse.value = v;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final media = MediaQuery.of(context);
    final topInset = media.padding.top + kToolbarHeight;
    _extent = media.textScaler.scale(AppTextStyles.largeTitle.fontSize!) *
            (AppTextStyles.largeTitle.height ?? 1.2) +
        AppSpacing.sm;

    final canPop = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    final showBack = widget.showBack ?? canPop;
    final leading = widget.leading ??
        (showBack
            ? _BackButton(
                label: widget.backLabel,
                onTap: widget.onBack ?? () => Navigator.maybePop(context),
              )
            : null);

    final bar = AppBar(
      automaticallyImplyLeading: false,
      leading: leading,
      leadingWidth: leading == null
          ? null
          : (widget.backLabel == null || widget.leading != null
              ? kToolbarHeight
              : _labelledBackWidth(widget.backLabel!, media)),
      centerTitle: true,
      // The large title is the one in the semantics tree; the compact copy
      // would make TalkBack read the page name twice.
      title: ExcludeSemantics(
        child: FadeTransition(
          opacity: _compactOpacity,
          child: Text(
            widget.compactTitle ?? widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.rowTitle.copyWith(color: p.label),
          ),
        ),
      ),
      actions: [
        ...widget.actions,
        const SizedBox(width: AppSpacing.sm),
      ],
    );

    Widget scroll = CustomScrollView(
      controller: widget.controller,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (widget.pinTopInset)
          SliverPersistentHeader(
            pinned: true,
            delegate: _InsetSpacer(topInset),
          ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(AppSpacing.xl,
              widget.pinTopInset ? 0 : topInset, AppSpacing.xl, AppSpacing.md),
          sliver: SliverToBoxAdapter(
            child: _LargeTitle(
              title: widget.title,
              subtitle: widget.subtitle,
              opacity: _largeOpacity,
              scale: _largeScale,
            ),
          ),
        ),
        ...widget.slivers,
        SliverToBoxAdapter(
          child: SizedBox(height: widget.bottomPadding + media.padding.bottom),
        ),
      ],
    );

    if (widget.onRefresh != null) {
      scroll = RefreshIndicator(
        onRefresh: widget.onRefresh!,
        edgeOffset: topInset,
        color: p.label,
        backgroundColor: p.raised,
        child: scroll,
      );
    }

    return Scaffold(
      backgroundColor: p.canvas,
      extendBodyBehindAppBar: true,
      appBar: widget.appBarBuilder?.call(context, _compactOpacity) ??
          GlassAppBar(disabled: glassDisabled(context), appBar: bar),
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: scroll,
      ),
    );
  }

  /// The back label's natural width (arrow + gap + text, scaled), capped at
  /// 40% of the bar so a long label still leaves the centred title room. A
  /// fixed width cut "Settings" to "Settin…" at 1.3x with the bar half empty.
  static double _labelledBackWidth(String label, MediaQueryData media) {
    final painter = TextPainter(
      text: TextSpan(
          text: label,
          style: AppTextStyles.rowTitle.copyWith(fontWeight: FontWeight.w500)),
      textDirection: TextDirection.ltr,
      textScaler: media.textScaler,
      maxLines: 1,
    )..layout();
    final natural = AppSpacing.md +
        AppIconSize.md +
        AppSpacing.xs +
        painter.width.ceilToDouble() +
        AppSpacing.xs;
    painter.dispose();
    return natural.clamp(kToolbarHeight, media.size.width * 0.4);
  }
}

/// Empty space the height of the glass bar, pinned so it stacks above any
/// later pinned header ([LargeTitleScaffold.pinTopInset]). Paints nothing, so
/// content still scrolls visibly under the glass.
class _InsetSpacer extends SliverPersistentHeaderDelegate {
  _InsetSpacer(this.extent);
  final double extent;

  @override
  double get minExtent => extent;
  @override
  double get maxExtent => extent;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      const SizedBox.expand();

  @override
  bool shouldRebuild(_InsetSpacer old) => old.extent != extent;
}

class _LargeTitle extends StatelessWidget {
  const _LargeTitle({
    required this.title,
    required this.subtitle,
    required this.opacity,
    required this.scale,
  });

  final String title;
  final Widget? subtitle;
  final Animation<double> opacity;
  final Animation<double> scale;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return FadeTransition(
      opacity: opacity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ScaleTransition(
            scale: scale,
            alignment: Alignment.centerLeft,
            child: Semantics(
              header: true,
              child: CatPerch.keepOut(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.largeTitle.copyWith(color: p.label),
                ),
              ),
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: AppSpacing.xs),
            DefaultTextStyle.merge(
              style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              child: CatPerch.keepOut(child: subtitle!),
            ),
          ],
        ],
      ),
    );
  }
}

class _BackButton extends StatelessWidget {
  const _BackButton({required this.label, required this.onTap});

  final String? label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: 'Back',
      excludeFromSemantics: true,
      child: TapTarget(
        onTap: onTap,
        label: label == null ? 'Back' : 'Back to $label',
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: AppSpacing.md),
          child: ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(AppIcons.back, size: AppIconSize.md, color: p.label),
                if (label != null) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      label!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.rowTitle
                          .copyWith(color: p.label, fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A trailing app-bar control: a 36dp circle on the neutral fill with an ink
/// glyph, inside a 48dp target. Pass [child] instead of [icon] for a custom
/// face (the Home avatar).
class CircleIconButton extends StatelessWidget {
  const CircleIconButton({
    super.key,
    this.icon,
    this.child,
    required this.tooltip,
    required this.onPressed,
  }) : assert(icon != null || child != null);

  final IconData? icon;
  final Widget? child;

  /// Also the semantics label: name the action ("Search"), not the glyph.
  final String tooltip;
  final VoidCallback onPressed;

  static const double visualSize = 36;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final face = child ??
        DecoratedBox(
          decoration: BoxDecoration(color: p.fill, shape: BoxShape.circle),
          child: Center(
            child: Icon(icon, size: AppIconSize.dense, color: p.label),
          ),
        );
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: tooltip,
        // excludeSemantics drops PressScale's own tap action from the tree,
        // so the node has to carry it or TalkBack cannot press it.
        onTap: onPressed,
        excludeSemantics: true,
        child: PressScale(
          scale: AppMotion.pressTile,
          onTap: onPressed,
          child: SizedBox.square(
            dimension: AppSpacing.tapTarget,
            child: Center(
              child: SizedBox.square(dimension: visualSize, child: face),
            ),
          ),
        ),
      ),
    );
  }
}
