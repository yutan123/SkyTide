import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'glass_motion_repaint.dart';

import 'theme.dart';

enum TideGlassPreset { base, dock, accentCapsule }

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
       premium = false,
       preset = TideGlassPreset.base;

  /// A lightly tinted lens tuned for scrolling chat surfaces.
  const TideLiquidGlass.chat({
    super.key,
    required this.child,
    required this.tint,
    required this.radius,
  }) : enabled = true,
       padding = null,
       interactive = false,
       clipExpansion = EdgeInsets.zero,
       premium = false,
       preset = TideGlassPreset.base;

  const TideLiquidGlass.dock({
    super.key,
    required this.child,
    this.radius = 28,
    this.padding,
    this.interactive = false,
    this.clipExpansion = EdgeInsets.zero,
  }) : tint = null,
       enabled = null,
       premium = false,
       preset = TideGlassPreset.dock;

  const TideLiquidGlass.accentCapsule({
    super.key,
    required this.child,
    this.radius = 20,
    this.padding,
    this.interactive = false,
    this.clipExpansion = EdgeInsets.zero,
  }) : tint = null,
       enabled = null,
       premium = false,
       preset = TideGlassPreset.accentCapsule;

  const TideLiquidGlass({
    super.key,
    required this.child,
    this.radius = 24,
    this.padding,
    this.interactive = false,
    this.premium = false,
    this.preset = TideGlassPreset.base,
    this.clipExpansion = EdgeInsets.zero,
    this.enabled,
  }) : tint = null;

  static const chatTintAlpha = .28;

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final bool interactive;
  final bool premium;
  final TideGlassPreset preset;
  final EdgeInsets clipExpansion;
  final bool? enabled;
  final Color? tint;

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
    if (widget.enabled case final enabled?) return enabled;
    final theme = TideTheme.of(context);
    return widget.preset == TideGlassPreset.dock
        ? theme.useDockLiquidGlass
        : theme.useLiquidGlass;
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
    final isPremium = widget.premium || widget.preset != TideGlassPreset.base;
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
    final shader = GlassMotionRepaint(
      motion: Listenable.merge(motion),
      child: AnimatedBuilder(
        animation: _flow,
        builder: (_, _) => AdaptiveGlass(
          shape: LiquidRoundedRectangle(borderRadius: widget.radius),
          settings: _settingsFor(theme),
          quality: isPremium ? GlassQuality.premium : GlassQuality.standard,
          useOwnLayer: true,
          allowElevation: isPremium,
          clipExpansion: widget.clipExpansion,
          child: const SizedBox.expand(),
        ),
      ),
    );
    final movingFrost = ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 7, sigmaY: 7),
        blendMode: BlendMode.src,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: _settingsFor(theme).glassColor,
            borderRadius: radius,
            border: Border.all(
              color: Colors.white.withValues(alpha: theme.isDark ? .15 : .30),
              width: .6,
            ),
          ),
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
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: routeMotion,
                builder: (_, _) {
                  // Predictive back can scale and fade the entire route.
                  // Use a local live blur while it moves instead of retaining
                  // a shader layer whose screen-space geometry can go stale.
                  final moving =
                      (gesture?.value ?? false) ||
                      (primary?.isAnimating ?? false) ||
                      (secondary?.isAnimating ?? false);
                  return moving ? movingFrost : shader;
                },
              ),
            ),
          ),
          // Keep inputs, focus and state mounted when changing render paths.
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

  LiquidGlassSettings _settingsFor(TideTheme theme) {
    if (widget.tint case final tint?) {
      return LiquidGlassSettings(
        glassColor: tint.withValues(alpha: TideLiquidGlass.chatTintAlpha),
        thickness: 9,
        blur: 1.4,
        refractiveIndex: 1.18,
        chromaticAberration: .06,
        fresnelStrength: .65,
        lightIntensity: .55,
        lightAngle: 5.35,
      );
    }
    final isPremium = widget.premium || widget.preset != TideGlassPreset.base;
    final (
      thickness,
      blur,
      refractiveIndex,
      chromaticAberration,
      lightIntensity,
      fresnelStrength,
    ) = switch (widget.preset) {
      TideGlassPreset.base => (18.0, 1.7, 1.18, .10, .58, .68),
      TideGlassPreset.dock => (20.0, 1.9, 1.21, .12, .64, .74),
      TideGlassPreset.accentCapsule => (18.0, 1.7, 1.19, .11, .60, .70),
    };
    return LiquidGlassSettings(
      glassColor: theme.isDark
          ? const Color(0x4D1B2028)
          : widget.preset == TideGlassPreset.accentCapsule
          ? theme.primary.withValues(alpha: .16)
          : const Color(0x38F8FBFF),
      thickness: isPremium ? thickness : 6,
      blur: isPremium ? blur : 2.2,
      refractiveIndex: isPremium ? refractiveIndex : 1.10,
      chromaticAberration: isPremium ? chromaticAberration : .01,
      lightAngle: 5.35 + _flow.value * math.pi * 2,
      lightIntensity: isPremium ? lightIntensity : .34,
      fresnelStrength: isPremium ? fresnelStrength : .34,
      saturation: 1.08,
      ambientStrength: .05,
      glowIntensity: widget.interactive ? .12 : 0,
      backerColor: theme.isDark
          ? const Color(0x52151A22)
          : const Color(0x30FFFFFF),
    );
  }

  Widget _content() =>
      Padding(padding: widget.padding ?? EdgeInsets.zero, child: widget.child);
}
