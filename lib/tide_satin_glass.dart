import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// A live, softly tinted blur shared by popovers and chat appearance.
class TideSatinGlassBackdrop extends StatelessWidget {
  const TideSatinGlassBackdrop({
    required this.radius,
    required this.tint,
    required this.dark,
    this.visibility = 1,
    this.showRim = false,
    this.softenTint = false,
    super.key,
  });

  final BorderRadius radius;
  final Color? tint;
  final bool dark;
  final double visibility;
  final bool showRim;
  final bool softenTint;

  static Color neutralTint(bool dark) =>
      dark ? const Color(0xFF17202F) : Colors.white;

  static Color softTint(bool dark, Color tint) =>
      Color.lerp(neutralTint(dark), tint.withValues(alpha: 1), .30)!;

  static double tintStrength(bool dark, {bool custom = false}) =>
      dark || custom ? .78 : .66;

  static Color rimColor(bool dark) =>
      Colors.white.withValues(alpha: dark ? .24 : .66);

  @override
  Widget build(BuildContext context) {
    final color = tint;
    final base = color == null
        ? neutralTint(dark)
        : softenTint
        ? softTint(dark, color)
        : color;
    final strength = tintStrength(dark, custom: color != null && !softenTint);
    final sigma = 20 * visibility;
    // Keep the blur outside the menu's Opacity layer so it can still read
    // the page behind the menu while the menu is opening or closing.
    return IgnorePointer(
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              border: showRim ? Border.all(color: rimColor(dark)) : null,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  base.withValues(alpha: (strength + .07) * visibility),
                  base.withValues(alpha: (strength - .07) * visibility),
                ],
              ),
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}
