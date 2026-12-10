import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'tide_appearance_surface.dart';
import 'tide_button_feedback.dart';
import 'tide_satin_glass.dart';
import 'theme.dart';

/// Supplies the trigger geometry and receives the closing animation's recoil.
class TidePopoverAnchor extends StatefulWidget {
  const TidePopoverAnchor({super.key, required this.builder});
  final WidgetBuilder builder;

  @override
  State<TidePopoverAnchor> createState() => _TidePopoverAnchorState();
}

class _TidePopoverAnchorState extends State<TidePopoverAnchor> {
  final _recoil = TideButtonRecoil();

  @override
  void dispose() {
    _recoil.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TideRecoilSurface(
    recoil: _recoil,
    child: Builder(builder: widget.builder),
  );
}

class _TidePopoverRoute<T> extends RawDialogRoute<T> {
  _TidePopoverRoute({
    required super.pageBuilder,
    required super.transitionDuration,
    required super.barrierLabel,
  }) : super(
         barrierColor: Colors.transparent,
         requestFocus: false,
         transitionBuilder: (_, _, _, child) => child,
       );

  @override
  Duration get reverseTransitionDuration =>
      Duration(milliseconds: math.min(140, transitionDuration.inMilliseconds));
}

/// SkyTide compact popovers: frosted over live wallpaper, 24px corners,
/// no dimming, 8px anchor gap, automatic safe-area/keyboard avoidance.
/// Menus default to 164px wide and 50px rows. Use the trigger's own context.
Future<T?> showTidePopover<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double width = 164,
  bool preferAbove = false,
  bool alignRight = false,
  Color? backgroundColor,
  double radius = 24,
  Duration duration = const Duration(milliseconds: 360),
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
  final trigger = context.findRenderObject()! as RenderBox;
  final anchor =
      trigger.localToGlobal(Offset.zero, ancestor: overlay) & trigger.size;
  final anchorState = context
      .findAncestorStateOfType<_TidePopoverAnchorState>();
  final originRoute = ModalRoute.of(context);
  final route = _TidePopoverRoute<T>(
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : duration,
    pageBuilder: (context, animation, secondaryAnimation) {
      final media = MediaQuery.of(context);
      final insets = EdgeInsets.fromLTRB(
        math.max(16, media.padding.left),
        math.max(12, media.padding.top),
        math.max(16, media.padding.right),
        math.max(12, math.max(media.padding.bottom, media.viewInsets.bottom)),
      );
      return AnimatedBuilder(
        animation: animation,
        child: Builder(builder: builder),
        builder: (context, child) {
          // One restrained overshoot; reverse closes directly into the trigger.
          final opening = animation.status != AnimationStatus.reverse;
          final t = opening
              ? const Cubic(0.2, 0.9, 0.3, 1.12).transform(animation.value)
              : Curves.easeInCubic.transform(animation.value);
          final opacity =
              ((opening ? animation.value / .18 : animation.value / .55)).clamp(
                0.0,
                1.0,
              );
          final theme = TideTheme.of(context);
          final frost = theme.useLiquidGlass && !media.highContrast;
          final corners = BorderRadius.circular(radius);
          final customFill =
              tideAppearanceFill(context, 'dialog.popover') ?? backgroundColor;
          final panel = Opacity(
            opacity: opacity,
            child: Material(
              color: frost ? Colors.transparent : customFill ?? theme.surface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: corners,
                side: BorderSide(
                  color: frost
                      ? TideSatinGlassBackdrop.rimColor(theme.isDark)
                      : theme.textStrong.withValues(alpha: .08),
                ),
              ),
              child: tideAppearanceSurface(
                context,
                'dialog.popover',
                SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: child,
                ),
                radius: corners,
                paintFill: false,
              ),
            ),
          );
          return CustomSingleChildLayout(
            delegate: TidePopoverLayout(
              anchor: anchor,
              insets: insets,
              width: width,
              preferAbove: preferAbove,
              alignRight: alignRight,
              progress: t,
            ),
            child: Transform.scale(
              scale: 0.08 + 0.92 * t,
              child: frost
                  ? Stack(
                      fit: StackFit.passthrough,
                      children: [
                        if (opacity > 0)
                          Positioned.fill(
                            child: TideSatinGlassBackdrop(
                              radius: corners,
                              tint: customFill,
                              dark: theme.isDark,
                              visibility: opacity,
                            ),
                          ),
                        panel,
                      ],
                    )
                  : panel,
            ),
          );
        },
      );
    },
  );
  final result = navigator.push(route);
  final animation = route.animation!;
  var recoiled = false;
  void recoil() {
    if (recoiled) return;
    recoiled = true;
    if (context.mounted &&
        anchorState?.mounted == true &&
        (originRoute?.isCurrent ?? true)) {
      anchorState!._recoil.play();
    }
  }

  void onReturn() {
    if (animation.status == AnimationStatus.reverse && animation.value <= .46) {
      recoil();
    }
  }

  animation.addListener(onReturn);
  route.completed.then((_) {
    animation.removeListener(onReturn);
    recoil(); // Also handles an instant dismissal or an interrupted frame.
  });
  return result;
}

/// Geometry is public to allow regression checks without a native view.
class TidePopoverLayout extends SingleChildLayoutDelegate {
  const TidePopoverLayout({
    required this.anchor,
    required this.insets,
    required this.width,
    required this.preferAbove,
    this.alignRight = false,
    this.progress = 1,
  });
  final Rect anchor;
  final EdgeInsets insets;
  final double width;
  final bool preferAbove;
  final bool alignRight;
  final double progress;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final available = math.max(0.0, constraints.maxWidth - insets.horizontal);
    final w = math.min(width, available);
    final above = anchor.top - 8 - insets.top;
    final below = constraints.maxHeight - insets.bottom - anchor.bottom - 8;
    return BoxConstraints(
      minWidth: w,
      maxWidth: w,
      maxHeight: math.max(0, math.max(above, below)),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = (alignRight ? anchor.right - childSize.width : anchor.left)
        .clamp(
          insets.left,
          math.max(insets.left, size.width - insets.right - childSize.width),
        );
    final above = anchor.top - 8 - childSize.height;
    final below = anchor.bottom + 8;
    final fitsAbove = above >= insets.top;
    final fitsBelow = below + childSize.height <= size.height - insets.bottom;
    final useAbove = preferAbove
        ? fitsAbove || !fitsBelow
        : !fitsBelow && fitsAbove;
    final top = (useAbove ? above : below).clamp(
      insets.top,
      math.max(insets.top, size.height - insets.bottom - childSize.height),
    );
    final end = Offset(left.toDouble(), top.toDouble());
    final origin = anchor.center - childSize.center(Offset.zero);
    return Offset.lerp(origin, end, progress)!;
  }

  @override
  bool shouldRelayout(TidePopoverLayout oldDelegate) =>
      anchor != oldDelegate.anchor ||
      insets != oldDelegate.insets ||
      width != oldDelegate.width ||
      preferAbove != oldDelegate.preferAbove ||
      alignRight != oldDelegate.alignRight ||
      progress != oldDelegate.progress;
}

class TidePopoverItem<T> extends StatelessWidget {
  const TidePopoverItem({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label;
  final T value;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    return TideInkButton(
      onTap: () => Navigator.of(context).pop(value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 22, color: theme.textStrong),
              const SizedBox(width: 18),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'TideFont',
                    fontSize: 16,
                    color: theme.textStrong,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
