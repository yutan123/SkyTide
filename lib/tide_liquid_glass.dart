import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'glass_motion_repaint.dart';
import 'tide_live_glass.dart';
import 'tide_glass_tuning.dart';

import 'theme.dart';
import 'wallpaper_readability.dart';

enum TideGlassPreset { base, dock, accentCapsule, island, dockLens }

class TideLiquidGlass extends StatefulWidget {
  const TideLiquidGlass.base({
    super.key,
    required this.child,
    this.radius = 12,
    this.padding,
    this.interactive = false,
    this.clipExpansion = EdgeInsets.zero,
    this.enabled,
  }) : tint = null,
       tuning = null,
       preset = TideGlassPreset.base;

  /// A lightly tinted lens tuned for scrolling chat surfaces.
  const TideLiquidGlass.chat({
    super.key,
    required this.child,
    required this.tint,
    this.tuning,
    required this.radius,
  }) : enabled = true,
       padding = null,
       interactive = false,
       clipExpansion = EdgeInsets.zero,
       preset = TideGlassPreset.base;

  const TideLiquidGlass.dock({
    super.key,
    required this.child,
    this.radius = 28,
    this.padding,
    this.interactive = false,
    this.clipExpansion = EdgeInsets.zero,
  }) : tint = null,
       tuning = null,
       enabled = null,
       preset = TideGlassPreset.dock;

  const TideLiquidGlass.accentCapsule({
    super.key,
    required this.child,
    this.radius = 20,
    this.padding,
    this.interactive = false,
    this.clipExpansion = EdgeInsets.zero,
    this.enabled,
  }) : tint = null,
       tuning = null,
       preset = TideGlassPreset.accentCapsule;

  const TideLiquidGlass({
    super.key,
    required this.child,
    this.radius = 24,
    this.padding,
    this.interactive = false,
    this.preset = TideGlassPreset.base,
    this.clipExpansion = EdgeInsets.zero,
    this.enabled,
  }) : tint = null,
       tuning = null;

  static const chatTintAlpha = .10;

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final bool interactive;
  final TideGlassPreset preset;
  final EdgeInsets clipExpansion;
  final bool? enabled;
  final Color? tint;
  final TideGlassTuning? tuning;

  @override
  State<TideLiquidGlass> createState() => _TideLiquidGlassState();
}

class _TideLiquidGlassState extends State<TideLiquidGlass>
    with TickerProviderStateMixin {
  late final AnimationController _flow = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncFlow();
  }

  @override
  void didUpdateWidget(covariant TideLiquidGlass oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncFlow();
  }

  bool get _glassEnabled {
    final theme = TideTheme.of(context);
    if (widget.preset == TideGlassPreset.dock ||
        widget.preset == TideGlassPreset.dockLens) {
      return theme.useDockLiquidGlass && (widget.enabled ?? true);
    }
    if (!theme.enableLiquidGlass) return false;
    if (widget.enabled case final enabled?) return enabled;
    return theme.useLiquidGlass;
  }

  void _syncFlow() {
    final enabled =
        widget.preset == TideGlassPreset.dock &&
        _glassEnabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (enabled && !_flow.isAnimating) {
      _flow.repeat();
    } else if (!enabled) {
      _flow.stop();
      _flow.value = 0;
    }
  }

  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 140),
    reverseDuration: const Duration(milliseconds: 220),
  );

  @override
  void dispose() {
    _flow.dispose();
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    if (!_glassEnabled) {
      return _content();
    }
    final route = ModalRoute.of(context);
    final primary = route?.animation;
    final secondary = route?.secondaryAnimation;
    final gesture = Navigator.maybeOf(context)?.userGestureInProgressNotifier;
    final routeMotion = Listenable.merge([primary, secondary, gesture]);
    final motion = <Listenable>[_press, routeMotion];
    // Include outer scrolling too: a shrink-wrapped grid has its own idle position.
    context.visitAncestorElements((element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        motion.add((element.state as ScrollableState).position);
      }
      return true;
    });
    final radius = BorderRadius.circular(widget.radius);
    final missingBackdrop = _missingBackdropColor(theme);
    final shader = GlassMotionRepaint(
      motion: Listenable.merge(motion),
      child: AnimatedBuilder(
        animation: _flow,
        builder: (_, _) => TideLiveGlass(
          radius: widget.radius,
          settings: _settingsFor(theme, missingBackdrop),
          clipExpansion: widget.clipExpansion,
        ),
      ),
    );
    final glass = ClipRRect(
      borderRadius: radius,
      clipBehavior: widget.clipExpansion == EdgeInsets.zero
          ? Clip.hardEdge
          : Clip.none,
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(child: IgnorePointer(child: shader)),
          _content(),
        ],
      ),
    );
    if (!widget.interactive) return glass;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapDown: (_) => _press.forward(),
      onTapUp: (_) => _press.reverse(),
      onTapCancel: () => _press.reverse(),
      child: AnimatedBuilder(
        animation: _press,
        builder: (context, child) => Transform.scale(
          scale: 1 - _press.value * 0.018,
          child: Transform.translate(
            offset: Offset(0, _press.value),
            child: child,
          ),
        ),
        child: glass,
      ),
    );
  }

  Color? _missingBackdropColor(TideTheme theme) {
    if (!theme.useLiquidGlass ||
        widget.preset == TideGlassPreset.dock ||
        widget.preset == TideGlassPreset.dockLens) {
      return null;
    }
    // Refraction can reach outside the route's current paint bounds while
    // it slides/scales. The shader uses this color only for missing sample
    // alpha; valid wallpaper and foreground pixels still refract live.
    return WallpaperPalette.maybeOf(context)?.representative ??
        theme.wallpaperPalette?.representative ??
        Color.alphaBlend(theme.wallpaperScrim, theme.pageBackground);
  }

  LiquidGlassSettings _settingsFor(TideTheme theme, Color? missingBackdrop) {
    final dock =
        widget.preset == TideGlassPreset.dock ||
        widget.preset == TideGlassPreset.dockLens;
    final tuning = dock
        ? TideGlassTuning.defaults
        : widget.tuning ?? theme.glassTuning;
    double refraction(double baseline) =>
        1 + (baseline - 1) * tuning.refraction;
    if (widget.tint case final tint?) {
      return LiquidGlassSettings(
        platformViewFallbackColor: missingBackdrop,
        glassColor: tint.withValues(alpha: TideLiquidGlass.chatTintAlpha),
        thickness: 20 * tuning.thickness,
        blur: .6 * tuning.blur,
        refractiveIndex: refraction(1.42),
        chromaticAberration: .12,
        fresnelStrength: .95 * tuning.highlight,
        lightIntensity: .85 * tuning.highlight,
        lightAngle: 5.35,
      );
    }
    final (
      thickness,
      blur,
      refractiveIndex,
      chromaticAberration,
      lightIntensity,
      fresnelStrength,
    ) = switch (widget.preset) {
      TideGlassPreset.base => (19.0, .55, 1.39, .12, .82, .92),
      TideGlassPreset.dock => (21.0, 1.2, 1.37, .12, .80, .90),
      TideGlassPreset.accentCapsule => (18.0, .9, 1.39, .12, .82, .92),
      TideGlassPreset.island => (19.0, .35, 1.39, .12, .82, .92),
      TideGlassPreset.dockLens => (18.0, .12, 1.51, .07, .69, .84),
    };
    final isIsland = widget.preset == TideGlassPreset.island;
    final isDockLens = widget.preset == TideGlassPreset.dockLens;
    final isCard = widget.preset == TideGlassPreset.base;
    return LiquidGlassSettings(
      platformViewFallbackColor: missingBackdrop,
      glassColor: isDockLens
          ? (theme.isDark ? const Color(0x06F8FBFF) : const Color(0x087F9DB5))
          : isIsland
          ? (theme.isDark ? const Color(0x101B2028) : const Color(0x10F8FBFF))
          : isCard
          ? (theme.isDark ? const Color(0x111B2028) : const Color(0x12F8FBFF))
          : theme.isDark
          ? const Color(0x241B2028)
          : widget.preset == TideGlassPreset.accentCapsule
          ? theme.primary.withValues(alpha: .16)
          : const Color(0x24F8FBFF),
      thickness: thickness * tuning.thickness,
      blur: blur * tuning.blur,
      refractiveIndex: refraction(refractiveIndex),
      chromaticAberration: chromaticAberration,
      lightAngle: 5.35 + _flow.value * math.pi * 2,
      lightIntensity: lightIntensity * tuning.highlight,
      fresnelStrength: fresnelStrength * tuning.highlight,
      saturation: 1.08,
      ambientStrength: .05,
      glowIntensity: widget.interactive ? .12 : 0,
      backerColor: isDockLens
          ? Colors.transparent
          : isIsland
          ? (theme.isDark ? const Color(0x22151A22) : const Color(0x14FFFFFF))
          : isCard
          ? (theme.isDark ? const Color(0x16151A22) : const Color(0x0CFFFFFF))
          : theme.isDark
          ? const Color(0x52151A22)
          : const Color(0x30FFFFFF),
    );
  }

  Widget _content() =>
      Padding(padding: widget.padding ?? EdgeInsets.zero, child: widget.child);
}
