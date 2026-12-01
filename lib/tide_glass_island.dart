import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'glass_motion_repaint.dart';
import 'theme.dart';
import 'tide_liquid_glass.dart';

/// SkyTide 的独立玻璃浮岛。静态内容与可交互动作共享同一套表面。
class TideGlassIsland extends StatelessWidget {
  const TideGlassIsland({
    super.key,
    required this.child,
    this.onPressed,
    this.tooltip,
    this.accent,
    this.circular = false,
  });

  static const double size = 48;
  static const double capsuleMinWidth = 92;

  final Widget child;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color? accent;
  final bool circular;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final radius = BorderRadius.circular(size / 2);
    final tint = accent;
    final content = Container(
      height: size,
      constraints: BoxConstraints(minWidth: circular ? size : capsuleMinWidth),
      width: circular ? size : null,
      padding: circular ? null : const EdgeInsets.symmetric(horizontal: 15),
      decoration: BoxDecoration(
        color: tint == null
            ? (theme.useLiquidGlass
                  ? Colors.transparent
                  : theme.surface.withValues(alpha: theme.isDark ? .64 : .62))
            : tint.withValues(alpha: theme.isDark ? .23 : .17),
        borderRadius: radius,
        border: Border.all(
          color:
              tint?.withValues(alpha: .25) ??
              (theme.isDark
                  ? Colors.white.withValues(alpha: .18)
                  : Color.alphaBlend(
                      Colors.white.withValues(alpha: .5),
                      theme.border,
                    )),
        ),
      ),
      child: Center(widthFactor: 1, heightFactor: 1, child: child),
    );
    final glass = theme.useLiquidGlass
        ? TideLiquidGlass(radius: size / 2, premium: true, child: content)
        : ClipRRect(
            borderRadius: radius,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: content,
            ),
          );
    final surface = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: (tint ?? Colors.black).withValues(
              alpha: theme.isDark ? .23 : .11,
            ),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: glass,
    );
    final action = onPressed;
    if (action == null) return surface;
    final button = _IslandButton(
      onPressed: action,
      radius: radius,
      repaintGlass: theme.useLiquidGlass,
      child: surface,
    );
    final label = tooltip;
    return label == null ? button : Tooltip(message: label, child: button);
  }
}

class _IslandButton extends StatefulWidget {
  const _IslandButton({
    required this.onPressed,
    required this.radius,
    required this.repaintGlass,
    required this.child,
  });

  final VoidCallback onPressed;
  final BorderRadius radius;
  final bool repaintGlass;
  final Widget child;

  @override
  State<_IslandButton> createState() => _IslandButtonState();
}

class _IslandButtonState extends State<_IslandButton>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(vsync: this, value: 1);
  Animatable<double> _scale = ConstantTween(1.0);

  void _highlight(bool pressed) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    final from = _scale.evaluate(_motion);
    _scale = Tween<double>(begin: from, end: pressed ? .91 : 1).chain(
      CurveTween(curve: pressed ? Curves.easeOutCubic : Curves.elasticOut),
    );
    _motion.duration = Duration(milliseconds: pressed ? 95 : 380);
    _motion.forward(from: 0);
  }

  void _activate() {
    // A quick tap (or keyboard activation) can arrive before the first
    // pressed frame. Give it a small impulse so it still rebounds.
    if (!MediaQuery.disableAnimationsOf(context) &&
        _scale.evaluate(_motion) > .985) {
      _scale = ConstantTween(.96);
      _highlight(false);
    }
    widget.onPressed();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: widget.radius,
          onTap: _activate,
          onHighlightChanged: _highlight,
          highlightColor: Colors.transparent,
          splashFactory: NoSplash.splashFactory,
          child: AnimatedBuilder(
            animation: _motion,
            child: widget.repaintGlass
                ? GlassMotionRepaint(motion: _motion, child: widget.child)
                : widget.child,
            builder: (_, child) => Transform.scale(
              scale: reduceMotion ? 1 : _scale.evaluate(_motion),
              transformHitTests: false,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Scroll-linked title and optional trailing action slide above the viewport.
/// The edge shade, back island and any pinned action stay in place.
class TideGlassIslandHeader extends StatelessWidget
    implements PreferredSizeWidget {
  const TideGlassIslandHeader({
    super.key,
    required this.title,
    this.onBack,
    this.subtitle,
    this.trailing,
    this.scrollController,
    this.scrollOffset,
    this.pinTrailing = false,
    this.bottom,
    this.toolbarHeight = height,
  });

  static const double height = TideGlassIsland.size + 20;

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final Widget? trailing;
  final ScrollController? scrollController;
  final ValueNotifier<double>? scrollOffset;
  final bool pinTrailing;
  final PreferredSizeWidget? bottom;
  final double toolbarHeight;

  @override
  Size get preferredSize =>
      Size.fromHeight(toolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final Listenable? motion = scrollOffset ?? scrollController;
    final top = MediaQuery.paddingOf(context).top;
    final String? caption = subtitle;
    final titleIsland = TideGlassIsland(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 2),
            style: TextStyle(
              fontSize: 18,
              fontFamily: 'TideFont',
              fontWeight: FontWeight.w700,
              color: theme.textStrong,
            ),
          ),
          if (caption != null &&
              MediaQuery.textScalerOf(context).scale(11) < 15)
            Text(
              caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontFamily: 'TideFont',
                color: theme.textWeak,
              ),
            ),
        ],
      ),
    );
    final back = TideGlassIsland(
      circular: true,
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      onPressed: onBack,
      child: Icon(
        Icons.arrow_back_ios_new_rounded,
        color: theme.textStrong,
        size: 18,
      ),
    );
    final rowActions = Row(
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: IgnorePointer(child: titleIsland),
          ),
        ),
        if (trailing != null && !pinTrailing) ...[
          const SizedBox(width: 8),
          Flexible(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: trailing,
            ),
          ),
        ],
      ],
    );

    final actions = motion != null && theme.useLiquidGlass
        ? GlassMotionRepaint(motion: motion, child: rowActions)
        : rowActions;

    Widget header(double offset, Widget? actions) {
      // Move at the same rate as the content until the whole capsule and
      // its shadow are above the screen (including the status-bar inset).
      final exitDistance =
          top + (toolbarHeight + TideGlassIsland.size) / 2 + 14;
      final lift = offset.clamp(0.0, exitDistance);
      final hidden = lift == exitDistance;
      return SizedBox(
        height: top + toolbarHeight,
        child: ClipRect(
          child: Stack(
            children: [
              if (motion != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const [0, .35, .68, 1],
                          colors: [
                            Colors.black.withValues(
                              alpha: theme.isDark ? .20 : .14,
                            ),
                            Colors.black.withValues(
                              alpha: theme.isDark ? .13 : .09,
                            ),
                            Colors.black.withValues(
                              alpha: theme.isDark ? .055 : .035,
                            ),
                            Colors.black.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned.fill(
                key: const ValueKey('island-row'),
                top: top,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      if (onBack != null) ...[back, const SizedBox(width: 9)],
                      Expanded(
                        child: ExcludeFocus(
                          excluding: hidden,
                          child: ExcludeSemantics(
                            excluding: hidden,
                            child: IgnorePointer(
                              ignoring: hidden,
                              child: Transform.translate(
                                offset: Offset(0, -lift),
                                child: actions,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (pinTrailing && trailing != null) ...[
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.sizeOf(context).width * .40,
                          ),
                          child: trailing!,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final row = motion == null
        ? header(0, actions)
        : AnimatedBuilder(
            animation: motion,
            child: actions,
            builder: (_, child) {
              final scroll = scrollController;
              return header(
                scrollOffset?.value ??
                    (scroll != null && scroll.hasClients ? scroll.offset : 0),
                child,
              );
            },
          );
    final lower = bottom;
    if (lower == null) return row;
    return Column(mainAxisSize: MainAxisSize.min, children: [row, lower]);
  }
}

/// Keeps existing platform-specific toolbars while sharing the SkyTide islands
/// across pushed settings and detail pages.
PreferredSizeWidget tidePageHeader(
  BuildContext context, {
  required String title,
  List<Widget> actions = const [],
  Widget? islandAction,
  bool showBack = true,
  Color legacyBackground = Colors.transparent,
}) {
  final theme = TideTheme.of(context);
  if (theme.usesMessagingLayout) {
    return AppBar(
      title: Text(
        title,
        style: const TextStyle(
          fontFamily: 'TideFont',
          fontWeight: FontWeight.w600,
        ),
      ),
      foregroundColor: theme.onBackgroundStrong,
      backgroundColor: legacyBackground,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      automaticallyImplyLeading: showBack,
      actions: actions,
    );
  }
  return TideGlassIslandHeader(
    title: title,
    onBack: showBack ? () => Navigator.maybePop(context) : null,
    pinTrailing: true,
    trailing:
        islandAction ??
        (actions.isEmpty
            ? null
            : IconTheme(
                data: IconThemeData(color: theme.onBackgroundIcon),
                child: TideGlassIsland(
                  circular: actions.length == 1,
                  child: actions.length == 1
                      ? actions.single
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final action in actions)
                              Flexible(child: action),
                          ],
                        ),
                ),
              )),
  );
}

/// SkyTide scrolls content under its floating islands instead of giving the
/// header a Scaffold app-bar slot. Other layouts keep their existing app bar.
class TideIslandScaffold extends StatefulWidget {
  const TideIslandScaffold({
    super.key,
    required this.header,
    required this.body,
    this.bottomNavigationBar,
    this.floatingActionButton,
    this.resizeToAvoidBottomInset,
    this.scrollIdentity,
  });

  final PreferredSizeWidget header;
  final Widget Function(double topInset) body;
  final Widget? bottomNavigationBar;
  final Widget? floatingActionButton;
  final bool? resizeToAvoidBottomInset;
  final Object? scrollIdentity;

  @override
  State<TideIslandScaffold> createState() => _TideIslandScaffoldState();
}

class _TideIslandScaffoldState extends State<TideIslandScaffold> {
  final _offset = ValueNotifier(0.0);
  double _nextOffset = 0;
  bool _queued = false;

  @override
  void didUpdateWidget(covariant TideIslandScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scrollIdentity != oldWidget.scrollIdentity ||
        widget.header.runtimeType != oldWidget.header.runtimeType) {
      _setOffset(0);
    }
  }

  void _setOffset(double value) {
    _nextOffset = value < 0 ? 0 : value;
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      _offset.value = _nextOffset;
    } else if (!_queued) {
      _queued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _queued = false;
        if (mounted) _offset.value = _nextOffset;
      });
    }
  }

  void _track(ScrollMetrics metrics, int depth) {
    if (depth == 0 && metrics.axisDirection == AxisDirection.down) {
      _setOffset(metrics.pixels - metrics.minScrollExtent);
    }
  }

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final header = widget.header;
    final floating = header is TideGlassIslandHeader;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: floating ? null : header,
      bottomNavigationBar: widget.bottomNavigationBar,
      floatingActionButton: widget.floatingActionButton,
      resizeToAvoidBottomInset: widget.resizeToAvoidBottomInset,
      body: floating
          ? TideGlassIslandViewport(
              header: TideGlassIslandHeader(
                title: header.title,
                subtitle: header.subtitle,
                onBack: header.onBack,
                trailing: header.trailing,
                pinTrailing: header.pinTrailing,
                bottom: header.bottom,
                toolbarHeight: header.toolbarHeight,
                scrollOffset: _offset,
              ),
              builder: (inset) => Builder(
                builder: (bodyContext) =>
                    NotificationListener<ScrollMetricsNotification>(
                      onNotification: (notice) {
                        _track(notice.metrics, notice.depth);
                        return false;
                      },
                      child: NotificationListener<ScrollNotification>(
                        onNotification: (notice) {
                          _track(notice.metrics, notice.depth);
                          return false;
                        },
                        child: MediaQuery.removePadding(
                          context: bodyContext,
                          removeTop: true,
                          child: widget.body(inset),
                        ),
                      ),
                    ),
              ),
            )
          : widget.body(0),
    );
  }
}

/// Places the islands above the scrollable rather than reserving an opaque
/// toolbar. [builder] receives the space to inset the first scroll item.
class TideGlassIslandViewport extends StatelessWidget {
  const TideGlassIslandViewport({
    super.key,
    required this.header,
    required this.builder,
  });

  final TideGlassIslandHeader header;
  final Widget Function(double topInset) builder;

  @override
  Widget build(BuildContext context) {
    final inset =
        MediaQuery.paddingOf(context).top + header.preferredSize.height;
    return Stack(
      fit: StackFit.expand,
      children: [
        builder(inset),
        PositionedDirectional(top: 0, start: 0, end: 0, child: header),
      ],
    );
  }
}
