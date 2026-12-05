import 'package:flutter/material.dart';

// Keep colors deterministic across frames. Adapt the surface or a whole text
// role, never individual pixels of a glyph or individual words.
double wallpaperContrast(Color foreground, Color background) {
  final a = Color.alphaBlend(foreground, background).computeLuminance();
  final b = background.computeLuminance();
  return a >= b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
}

Color wallpaperForeground(
  Color preferred,
  Color background, {
  double target = 4.5,
}) {
  if (wallpaperContrast(preferred, background) >= target) return preferred;
  final opaque = preferred.withValues(alpha: 1);
  if (wallpaperContrast(opaque, background) >= target) return opaque;
  double amount(Color shade) {
    if (wallpaperContrast(shade, background) < target) return double.infinity;
    var low = 0.0;
    var high = 1.0;
    for (var i = 0; i < 10; i++) {
      final mid = (low + high) / 2;
      if (wallpaperContrast(Color.lerp(opaque, shade, mid)!, background) >=
          target) {
        high = mid;
      } else {
        low = mid;
      }
    }
    return high;
  }

  final darker = amount(Colors.black);
  final lighter = amount(Colors.white);
  if (darker.isFinite || lighter.isFinite) {
    return darker <= lighter
        ? Color.lerp(opaque, Colors.black, darker)!
        : Color.lerp(opaque, Colors.white, lighter)!;
  }
  return wallpaperContrast(Colors.black, background) >=
          wallpaperContrast(Colors.white, background)
      ? Colors.black
      : Colors.white;
}

/// A local layer behind the whole content group. Use sampled wallpaper colors
/// where available, or neutral extremes for an unknown/moving backdrop.
Color wallpaperLocalTint(
  Color foreground,
  Iterable<Color> backgrounds, {
  double target = 4.5,
  double maxOpacity = .58,
}) {
  final ink = foreground.withValues(alpha: 1);
  final darkInk = ink.computeLuminance() < .18;
  final tint = darkInk ? Colors.white : Colors.black;
  bool readable(double opacity) => backgrounds.every(
    (background) =>
        wallpaperContrast(
          foreground,
          Color.alphaBlend(tint.withValues(alpha: opacity), background),
        ) >=
        target,
  );
  if (readable(0)) return Colors.transparent;
  var low = 0.0;
  var high = maxOpacity;
  for (var i = 0; i < 8; i++) {
    final mid = (low + high) / 2;
    if (readable(mid)) {
      high = mid;
    } else {
      low = mid;
    }
  }
  return tint.withValues(alpha: high);
}

/// A small neutral halo for exposed text, rather than dimming the entire image.
List<Shadow> wallpaperTextHalo(Color foreground) => [
  Shadow(
    color: foreground.computeLuminance() < .18
        ? const Color(0xCFFFFFFF)
        : const Color(0xCF000000),
    blurRadius: 3,
  ),
];

const wallpaperUnknownBackdrop = [Colors.black, Colors.white];

Widget wallpaperTintLayer({
  required Color tint,
  required BorderRadiusGeometry radius,
  required Widget child,
}) => DecoratedBox(
  decoration: BoxDecoration(
    color: tint.a == 0 ? null : tint,
    borderRadius: radius,
  ),
  child: child,
);

class LocalWallpaperReadability extends InheritedWidget {
  const LocalWallpaperReadability({
    super.key,
    required this.active,
    required super.child,
  });

  final bool active;

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<LocalWallpaperReadability>()
          ?.active ??
      false;

  @override
  bool updateShouldNotify(LocalWallpaperReadability oldWidget) =>
      active != oldWidget.active;
}

extension WallpaperTextTheme on TextTheme {
  TextTheme withWallpaperHalo(Color foreground) {
    TextStyle? protect(TextStyle? style) => style?.copyWith(
      shadows: style.shadows ?? wallpaperTextHalo(style.color ?? foreground),
    );
    return TextTheme(
      displayLarge: protect(displayLarge),
      displayMedium: protect(displayMedium),
      displaySmall: protect(displaySmall),
      headlineLarge: protect(headlineLarge),
      headlineMedium: protect(headlineMedium),
      headlineSmall: protect(headlineSmall),
      titleLarge: protect(titleLarge),
      titleMedium: protect(titleMedium),
      titleSmall: protect(titleSmall),
      bodyLarge: protect(bodyLarge),
      bodyMedium: protect(bodyMedium),
      bodySmall: protect(bodySmall),
      labelLarge: protect(labelLarge),
      labelMedium: protect(labelMedium),
      labelSmall: protect(labelSmall),
    );
  }
}
