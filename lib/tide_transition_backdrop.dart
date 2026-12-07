import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

class TideScrollBehavior extends MaterialScrollBehavior {
  const TideScrollBehavior({required this.wallpaperGlass});

  final bool wallpaperGlass;

  // Android stretch filters the entire viewport into another render target.
  // The glass inside it can no longer read the wallpaper behind the viewport.
  // Disable only the decoration, not scroll physics or notifications.
  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => wallpaperGlass && getPlatform(context) == TargetPlatform.android
      ? child
      : super.buildOverscrollIndicator(context, child, details);

  @override
  bool shouldNotify(ScrollBehavior oldDelegate) =>
      oldDelegate is! TideScrollBehavior ||
      wallpaperGlass != oldDelegate.wallpaperGlass;
}

/// Paints a viewport-aligned copy of the existing wallpaper inside a native
/// route fade. A partial opacity layer can isolate its children from the
/// backdrop on Android; supply the same pixels there without replacing the
/// platform's animation or taking a snapshot of the page.
class TideTransitionBackdrop extends SingleChildRenderObjectWidget {
  const TideTransitionBackdrop({
    super.key,
    required this.motion,
    required super.child,
  });

  final Listenable motion;

  static const imageKey = ValueKey('tide-transition-wallpaper');

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTransitionBackdrop(motion);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderProxyBox renderObject,
  ) => (renderObject as _RenderTransitionBackdrop).motion = motion;
}

class _RenderTransitionBackdrop extends RenderProxyBox {
  _RenderTransitionBackdrop(this._motion);

  Listenable _motion;

  set motion(Listenable value) {
    if (identical(value, _motion)) return;
    if (attached) _motion.removeListener(markNeedsPaint);
    _motion = value;
    if (attached) _motion.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _motion.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _motion.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    var insideFade = false;
    for (RenderObject? node = parent; node != null; node = node.parent) {
      final opacity = switch (node) {
        RenderAnimatedOpacity(:final opacity) => opacity.value,
        RenderOpacity(:final opacity) => opacity,
        _ => 1.0,
      };
      final alpha = Color.getAlphaFromOpacity(opacity);
      if (alpha > 0 && alpha < 255) {
        insideFade = true;
        break;
      }
    }
    if (!insideFade || child == null) return;

    final toLocal = Matrix4.tryInvert(getTransformTo(null));
    if (toLocal == null) return;
    context.pushClipRect(needsCompositing, offset, Offset.zero & size, (
      context,
      offset,
    ) {
      context.pushTransform(needsCompositing, offset, toLocal, super.paint);
    });
  }
}
