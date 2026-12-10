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
  }) : _primary = primary,
       _secondary = secondary,
       backgrounds = List.unmodifiable([
         for (final color in samples)
           Color.alphaBlend(scrim, Color.alphaBlend(color, background)),
       ]) {
    final ordered = backgrounds.toList()
      ..sort((a, b) => a.computeLuminance().compareTo(b.computeLuminance()));
    representative = ordered.isEmpty
        ? background
        : ordered[ordered.length ~/ 2];
    strong = wallpaperInk(primary, backgrounds, target: 7);
    final weak = wallpaperInk(secondary, backgrounds, target: 5.5);
    this.weak =
        (weak.computeLuminance() < .18) == (strong.computeLuminance() < .18)
        ? weak
        : strong;
  }

  final List<Color> backgrounds;
  final Color _primary, _secondary;
  final _surfacePalettes = <Color, WallpaperPalette>{};

  /// Reuse one palette for every instance of a tinted see-through surface.
  /// The samples are still whole-wallpaper samples, never the scrolling crop.
  WallpaperPalette onFill(Color fill) {
    if (fill.a == 0) return this;
    if (_surfacePalettes.length >= 32) _surfacePalettes.clear();
    return _surfacePalettes.putIfAbsent(
      fill,
      () => WallpaperPalette(
        samples: backgrounds,
        scrim: fill,
        background: representative,
        primary: _primary,
        secondary: _secondary,
      ),
    );
  }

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

/// Give labels the ink for the surface they actually sit on. An opaque
/// surface starts a new boundary; it must not see the route's wallpaper ink.
Widget wallpaperSurfaceText(
  BuildContext context,
  Widget child, {
  required bool onWallpaper,
  Color fill = Colors.transparent,
}) {
  final scope = context.dependOnInheritedWidgetOfExactType<_WallpaperScope>();
  final outer = scope?.palette;
  if (outer == null || (onWallpaper && fill.a == 0)) return child;
  final palette = onWallpaper && fill.a < 1 ? outer.onFill(fill) : null;
  return _wallpaperTextScope(scope!.baseTheme, palette, child);
}

/// Modal routes may capture the wallpaper-tinted Material theme without
/// carrying its wallpaper scope. Read the live base theme above the Navigator
/// instead, and explicitly fence off wallpaper colors inside the panel.
Widget wallpaperOpaquePanel(BuildContext context, Widget child) {
  final host = Navigator.of(context).context;
  final scope = host.dependOnInheritedWidgetOfExactType<_WallpaperScope>();
  return _wallpaperTextScope(scope?.baseTheme ?? Theme.of(host), null, child);
}

Widget _wallpaperTextScope(
  ThemeData base,
  WallpaperPalette? palette,
  Widget child,
) {
  return _WallpaperScope(
    palette: palette,
    baseTheme: base,
    child: Theme(
      data: palette == null
          ? base
          : base.copyWith(
              textTheme: base.textTheme.apply(
                bodyColor: palette.strong,
                displayColor: palette.strong,
              ),
              iconTheme: base.iconTheme.copyWith(color: palette.strong),
              listTileTheme: base.listTileTheme.copyWith(
                textColor: palette.strong,
                iconColor: palette.strong,
              ),
            ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: palette?.strong ?? base.colorScheme.onSurface),
        child: child,
      ),
    ),
  );
}

Color wallpaperRoleColor(
  BuildContext context,
  Color fallback, {
  bool secondary = false,
}) {
  final palette = WallpaperPalette.maybeOf(context);
  return palette == null
      ? fallback
      : secondary
      ? palette.weak
      : palette.strong;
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
    if (palette == null && parent?.palette == null) {
      return _WallpaperScope(
        palette: null,
        baseTheme: material,
        child: widget.child,
      );
    }
    return _wallpaperTextScope(material, palette, widget.child);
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
    this.textAlign,
    this.softWrap,
    this.secondary = false,
    this.enabled = true,
  });
  final String data;
  final TextStyle style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextScaler? textScaler;
  final TextAlign? textAlign;
  final bool? softWrap;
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
      textAlign: textAlign,
      softWrap: softWrap,
    );
  }
}
