import 'dart:typed_data';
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

/// Shares a tiny decoded copy of the image, never screenshots the glass layer.
class WallpaperSampleSurface extends StatefulWidget {
  const WallpaperSampleSurface({
    super.key,
    required this.image,
    required this.child,
    this.scrim = Colors.transparent,
    this.background = Colors.transparent,
    this.inheritWhenEmpty = false,
  });

  final ImageProvider? image;
  final Widget child;
  final Color scrim, background;
  final bool inheritWhenEmpty;

  @override
  State<WallpaperSampleSurface> createState() => _WallpaperSampleSurfaceState();
}

class _WallpaperSampleSurfaceState extends State<WallpaperSampleSurface> {
  final _bounds = GlobalKey();
  ImageStream? _stream;
  Uint8List? _pixels;
  double _aspect = 1;
  int _generation = 0;
  static const _size = 48;

  late final _listener = ImageStreamListener((frame, synchronousCall) {
    final generation = ++_generation;
    _readFrame(frame, generation);
  }, onError: (_, _) {});

  Future<void> _readFrame(ImageInfo frame, int generation) async {
    try {
      final image = frame.image;
      final aspect = image.width / image.height;
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        const Rect.fromLTWH(0, 0, 48, 48),
        Paint()..filterQuality = FilterQuality.medium,
      );
      final picture = recorder.endRecording();
      try {
        final thumbnail = await picture.toImage(_size, _size);
        try {
          final data = await thumbnail.toByteData(
            format: ui.ImageByteFormat.rawStraightRgba,
          );
          if (!mounted || generation != _generation || data == null) return;
          setState(() {
            _aspect = aspect;
            _pixels = data.buffer.asUint8List(
              data.offsetInBytes,
              data.lengthInBytes,
            );
          });
        } finally {
          thumbnail.dispose();
        }
      } finally {
        picture.dispose();
      }
    } catch (_) {
      // A sampling failure must not prevent the wallpaper from rendering.
    } finally {
      frame.dispose();
    }
  }

  void _resolve() {
    final image = widget.image;
    final next = image?.resolve(createLocalImageConfiguration(context));
    if (next?.key == _stream?.key) return;
    _generation++;
    _pixels = null;
    _stream?.removeListener(_listener);
    _stream = next;
    next?.addListener(_listener);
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
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final parent = widget.inheritWhenEmpty && widget.image == null
        ? context.dependOnInheritedWidgetOfExactType<_WallpaperSamples>()
        : null;
    return _WallpaperSamples(
      bounds: parent?.bounds ?? _bounds,
      pixels: parent?.pixels ?? _pixels,
      aspect: parent?.aspect ?? _aspect,
      scrim: parent?.scrim ?? widget.scrim,
      background: parent?.background ?? widget.background,
      child: KeyedSubtree(key: _bounds, child: widget.child),
    );
  }
}

class _WallpaperSamples extends InheritedWidget {
  const _WallpaperSamples({
    required this.bounds,
    required this.pixels,
    required this.aspect,
    required this.scrim,
    required this.background,
    required super.child,
  });
  final GlobalKey bounds;
  final Uint8List? pixels;
  final double aspect;
  final Color scrim, background;

  Color inkFor(RenderBox text, Color preferred, double target) {
    final bytes = pixels;
    final root = bounds.currentContext?.findRenderObject();
    if (bytes == null ||
        root is! RenderBox ||
        !root.hasSize ||
        !text.hasSize ||
        root.size.isEmpty ||
        text.size.isEmpty)
      return preferred;
    final rect = MatrixUtils.transformRect(
      text.getTransformTo(root),
      Offset.zero & text.size,
    );
    final viewport = Offset.zero & root.size;
    if (!rect.overlaps(viewport)) return preferred;
    final area = rect.intersect(viewport);
    final source = Size(aspect, 1);
    final crop = Alignment.center.inscribe(
      applyBoxFit(BoxFit.cover, source, root.size).source,
      Offset.zero & source,
    );
    const size = _WallpaperSampleSurfaceState._size;
    final samples = <Color>[];
    for (var y = 0; y < 3; y++) {
      for (var x = 0; x < 7; x++) {
        final u = (area.left + area.width * (x + .5) / 7) / viewport.width;
        final v = (area.top + area.height * (y + .5) / 3) / viewport.height;
        final px = (((crop.left + crop.width * u) / aspect) * size)
            .floor()
            .clamp(0, size - 1);
        final py = ((crop.top + crop.height * v) * size).floor().clamp(
          0,
          size - 1,
        );
        final i = (py * size + px) * 4;
        samples.add(
          Color.alphaBlend(
            scrim,
            Color.alphaBlend(
              Color.fromARGB(
                bytes[i + 3],
                bytes[i],
                bytes[i + 1],
                bytes[i + 2],
              ),
              background,
            ),
          ),
        );
      }
    }
    return wallpaperInk(preferred, samples, target: target);
  }

  @override
  bool updateShouldNotify(_WallpaperSamples oldWidget) =>
      bounds != oldWidget.bounds ||
      pixels != oldWidget.pixels ||
      aspect != oldWidget.aspect ||
      scrim != oldWidget.scrim ||
      background != oldWidget.background;
}

/// Use only for text directly over the wallpaper, not text on opaque panels.
class WallpaperText extends StatefulWidget {
  const WallpaperText(
    this.data, {
    super.key,
    required this.style,
    this.maxLines,
    this.overflow,
    this.textScaler,
    this.target = 4.5,
    this.enabled = true,
  });
  final String data;
  final TextStyle style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextScaler? textScaler;
  final double target;
  final bool enabled;

  @override
  State<WallpaperText> createState() => _WallpaperTextState();
}

class _WallpaperTextState extends State<WallpaperText> {
  _WallpaperSamples? _samples;
  final _motion = <Listenable>{};
  bool _queued = false;
  Color? _ink;

  void _updateMotion() {
    for (final item in _motion) {
      item.removeListener(_schedule);
    }
    _motion.clear();
    if (_samples?.pixels == null || !widget.enabled) return;
    final route = ModalRoute.of(context);
    if (route?.animation case final animation?) _motion.add(animation);
    if (route?.secondaryAnimation case final animation?) _motion.add(animation);
    context.visitAncestorElements((element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        _motion.add((element.state as ScrollableState).position);
      }
      return true;
    });
    for (final item in _motion) {
      item.addListener(_schedule);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _samples = context.dependOnInheritedWidgetOfExactType<_WallpaperSamples>();
    _updateMotion();
    _schedule();
  }

  @override
  void didUpdateWidget(covariant WallpaperText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) _updateMotion();
    if (oldWidget.style.color != widget.style.color) _ink = null;
    _schedule();
  }

  void _schedule() {
    if (_queued || _samples?.pixels == null || !widget.enabled) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (!mounted || !widget.enabled) return;
      final render = context.findRenderObject();
      final preferred = widget.style.color;
      if (render is! RenderBox || preferred == null || !render.attached) return;
      final next = _samples?.inkFor(render, preferred, widget.target);
      if (next != _ink) setState(() => _ink = next);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    for (final item in _motion) {
      item.removeListener(_schedule);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Subscribe to viewport changes (rotation/keyboard) as well as scrolling.
    MediaQuery.sizeOf(context);
    _schedule();
    return Text(
      widget.data,
      style: widget.style.copyWith(
        color: widget.enabled && _samples?.pixels != null ? _ink : null,
      ),
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      textScaler: widget.textScaler,
    );
  }
}
