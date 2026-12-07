import 'dart:ui' as ui;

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

const wallpaperUnknownBackdrop = [Colors.black, Colors.white];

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

/// Select one ink for the entire run. Ignore isolated bright/dark details,
/// but use the lower contrast portion of the actual text area, not its mean.
Color wallpaperInk(
  Color preferred,
  List<Color> backgrounds, {
  double target = 4.5,
}) {
  if (backgrounds.isEmpty) return preferred;
  final sorted = backgrounds.toList()
    ..sort((a, b) => a.computeLuminance().compareTo(b.computeLuminance()));
  final trim = sorted.length ~/ 5;
  final darkBackdrop = sorted[trim];
  final lightBackdrop = sorted[sorted.length - trim - 1];
  double score(Color ink) {
    final contrasts =
        backgrounds.map((bg) => wallpaperContrast(ink, bg)).toList()..sort();
    return contrasts[trim];
  }

  if (score(preferred) >= target) return preferred;
  final dark = wallpaperForeground(preferred, darkBackdrop, target: target);
  final light = wallpaperForeground(preferred, lightBackdrop, target: target);
  final candidates = [dark, light, Colors.black, Colors.white];
  final original = HSLColor.fromColor(preferred);
  var best = preferred;
  var bestScore = score(best);
  var bestDistance = double.infinity;
  for (final ink in candidates) {
    final contrast = score(ink);
    final distance = (original.lightness - HSLColor.fromColor(ink).lightness)
        .abs();
    if (contrast >= target
        ? bestScore < target || distance < bestDistance
        : bestScore < target && contrast > bestScore) {
      best = ink;
      bestScore = contrast;
      bestDistance = distance;
    }
  }
  return best;
}

/// Sample the entire image, not the current crop or a scrolling text box.
Future<List<Color>> sampleWholeWallpaper(ui.Image image) async {
  const grid = 24;
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    const Rect.fromLTWH(0, 0, 24, 24),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  ui.Image? thumbnail;
  try {
    thumbnail = await picture.toImage(grid, grid);
    final bytes = await thumbnail.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (bytes == null) return const [];
    return List.unmodifiable([
      for (var i = 0; i < bytes.lengthInBytes; i += 4)
        Color.fromARGB(
          bytes.getUint8(i + 3),
          bytes.getUint8(i),
          bytes.getUint8(i + 1),
          bytes.getUint8(i + 2),
        ),
    ]);
  } finally {
    thumbnail?.dispose();
    picture.dispose();
  }
}

/// One contrast direction per wallpaper. Secondary text can use a nearby
/// neutral shade, but never flips to the opposite polarity of primary text.
class WallpaperPalette {
  WallpaperPalette({
    required List<Color> samples,
    required Color scrim,
    required Color background,
    required Color primary,
    required Color secondary,
  }) : backgrounds = List.unmodifiable([
         for (final color in samples)
           Color.alphaBlend(scrim, Color.alphaBlend(color, background)),
       ]) {
    final ordered = backgrounds.toList()
      ..sort((a, b) => a.computeLuminance().compareTo(b.computeLuminance()));
    representative = ordered.isEmpty
        ? background
        : ordered[ordered.length ~/ 2];
    strong = wallpaperInk(primary, backgrounds);
    final weak = wallpaperInk(secondary, backgrounds);
    this.weak =
        (weak.computeLuminance() < .18) == (strong.computeLuminance() < .18)
        ? weak
        : strong;
  }

  final List<Color> backgrounds;
  late final Color representative;
  late final Color strong;
  late final Color weak;

  static WallpaperPalette? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_WallpaperScope>()?.palette;
}

class _WallpaperScope extends InheritedWidget {
  const _WallpaperScope({
    required this.palette,
    required this.baseTheme,
    required super.child,
  });

  final WallpaperPalette? palette;
  final ThemeData baseTheme;

  @override
  bool updateShouldNotify(_WallpaperScope oldWidget) =>
      palette != oldWidget.palette || baseTheme != oldWidget.baseTheme;
}

/// Keep inherited Material labels readable on opaque surfaces even when
/// the wallpaper behind them needs the opposite text color.
Widget wallpaperSurfaceText(
  BuildContext context,
  Widget child, {
  required bool onWallpaper,
}) {
  if (onWallpaper) return child;
  final scope = context.dependOnInheritedWidgetOfExactType<_WallpaperScope>();
  if (scope?.palette == null) return child;
  final base = scope!.baseTheme;
  return _WallpaperScope(
    palette: null,
    baseTheme: base,
    child: Theme(
      data: base,
      child: DefaultTextStyle.merge(
        style: TextStyle(color: base.colorScheme.onSurface),
        child: child,
      ),
    ),
  );
}

/// Reuse the palette from the app theme for the global wallpaper; a local
/// override (such as a bot wallpaper) resolves its own image once.
class WallpaperSampleSurface extends StatefulWidget {
  const WallpaperSampleSurface({
    super.key,
    this.image,
    this.palette,
    required this.child,
    this.scrim = Colors.transparent,
    this.background = Colors.white,
    this.inheritWhenEmpty = false,
  });

  final ImageProvider? image;
  final WallpaperPalette? palette;
  final Widget child;
  final Color scrim, background;
  final bool inheritWhenEmpty;

  @override
  State<WallpaperSampleSurface> createState() => _WallpaperSampleSurfaceState();
}

class _WallpaperSampleSurfaceState extends State<WallpaperSampleSurface> {
  ImageStream? _stream;
  bool _listening = false;
  List<Color> _colors = const [];
  (Color, Color, Color, Color)? _paletteKey;
  WallpaperPalette? _palette;
  int _generation = 0;

  late final ImageStreamListener _listener = ImageStreamListener((frame, _) {
    _stopListening();
    _readFrame(frame, _generation);
  }, onError: (_, _) => _stopListening());

  Future<void> _readFrame(ImageInfo frame, int generation) async {
    try {
      final colors = await sampleWholeWallpaper(frame.image);
      if (!mounted || generation != _generation) return;
      setState(() {
        _palette = null;
        _colors = colors;
      });
    } catch (_) {
      // A sampling failure must not prevent the wallpaper from rendering.
    } finally {
      frame.dispose();
    }
  }

  void _stopListening() {
    if (!_listening) return;
    _listening = false;
    _stream?.removeListener(_listener);
  }

  void _resolve() {
    final next = widget.image?.resolve(createLocalImageConfiguration(context));
    if (next?.key == _stream?.key) return;
    _generation++;
    _colors = const [];
    _palette = null;
    _stopListening();
    _stream = next;
    if (next != null) {
      _listening = true;
      next.addListener(_listener);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant WallpaperSampleSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) _resolve();
  }

  @override
  void dispose() {
    _stopListening();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var palette = widget.palette;
    if (widget.image != null && _colors.isNotEmpty) {
      final scheme = ColorScheme.of(context);
      final key = (
        widget.scrim,
        widget.background,
        scheme.onSurface,
        scheme.onSurfaceVariant,
      );
      if (_palette == null || _paletteKey != key) {
        _paletteKey = key;
        _palette = WallpaperPalette(
          samples: _colors,
          scrim: key.$1,
          background: key.$2,
          primary: key.$3,
          secondary: key.$4,
        );
      }
      palette = _palette;
    } else if (widget.inheritWhenEmpty &&
        widget.image == null &&
        palette == null) {
      palette = WallpaperPalette.maybeOf(context);
    }
    final parent = context
        .dependOnInheritedWidgetOfExactType<_WallpaperScope>();
    final material = parent?.baseTheme ?? Theme.of(context);
    final child = Theme(
      data: palette == null
          ? material
          : material.copyWith(
              textTheme: material.textTheme.apply(
                bodyColor: palette.strong,
                displayColor: palette.strong,
              ),
              iconTheme: material.iconTheme.copyWith(color: palette.strong),
              listTileTheme: material.listTileTheme.copyWith(
                textColor: palette.strong,
                iconColor: palette.strong,
              ),
            ),
      child: DefaultTextStyle.merge(
        style: TextStyle(
          color:
              palette?.strong ??
              (parent?.palette == null ? null : material.colorScheme.onSurface),
        ),
        child: widget.child,
      ),
    );
    return _WallpaperScope(palette: palette, baseTheme: material, child: child);
  }
}

/// Use only for text directly over wallpaper or translucent glass.
class WallpaperText extends StatelessWidget {
  const WallpaperText(
    this.data, {
    super.key,
    required this.style,
    this.maxLines,
    this.overflow,
    this.textScaler,
    this.secondary = false,
    this.enabled = true,
  });
  final String data;
  final TextStyle style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextScaler? textScaler;
  final bool secondary;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final palette = enabled ? WallpaperPalette.maybeOf(context) : null;
    return Text(
      data,
      style: style.foreground != null || palette == null
          ? style
          : style.copyWith(color: secondary ? palette.weak : palette.strong),
      maxLines: maxLines,
      overflow: overflow,
      textScaler: textScaler,
    );
  }
}
