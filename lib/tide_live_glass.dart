import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

// These are the renderer seams for the pinned 0.30.2 dependency. Upstream
// freezes its matte during scale for pre-captured textures. SkyTide uses
// only a live backdrop, so its matte must use the current paint transform.
// ignore: implementation_imports
import 'package:liquid_glass_widgets/src/renderer/internal/multi_shader_builder.dart';
// ignore: implementation_imports
import 'package:liquid_glass_widgets/src/renderer/liquid_glass.dart';
// ignore: implementation_imports
import 'package:liquid_glass_widgets/src/renderer/liquid_glass_render_scope.dart';
// ignore: implementation_imports
import 'package:liquid_glass_widgets/src/renderer/rendering/liquid_glass_layer.dart';
// ignore: implementation_imports
import 'package:liquid_glass_widgets/src/renderer/rendering/liquid_glass_render_object.dart';
// ignore: implementation_imports
import 'package:liquid_glass_widgets/src/renderer/shaders.dart';

class TideLiveGlass extends StatefulWidget {
  const TideLiveGlass({
    super.key,
    required this.radius,
    required this.settings,
    required this.clipExpansion,
  });

  final double radius;
  final LiquidGlassSettings settings;
  final EdgeInsets clipExpansion;

  @override
  State<TideLiveGlass> createState() => _TideLiveGlassState();
}

class _TideLiveGlassState extends State<TideLiveGlass> {
  late final _link = GeometryRenderLink();

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shape = LiquidRoundedRectangle(borderRadius: widget.radius);
    final fallback = AdaptiveGlass(
      shape: shape,
      settings: widget.settings,
      quality: GlassQuality.standard,
      useOwnLayer: true,
      clipExpansion: widget.clipExpansion,
      child: const SizedBox.expand(),
    );
    if (!ui.ImageFilter.isShaderFilterSupported ||
        GlassAccessibilityData.of(context).reduceTransparency) {
      return fallback;
    }
    return LiquidGlassRenderScope(
      settings: widget.settings,
      child: InheritedGeometryRenderLink(
        link: _link,
        child: ShaderBuilder(
          assetKey: ShaderKeys.liquidGlassRender,
          (context, shader, _) => _LiveBackdrop(
            shader: shader,
            link: _link,
            settings: widget.settings,
            clipExpansion: widget.clipExpansion,
            child: LiquidGlass.grouped(
              shape: shape,
              child: const SizedBox.expand(),
            ),
          ),
          child: fallback,
        ),
      ),
    );
  }
}

class _LiveBackdrop extends SingleChildRenderObjectWidget {
  const _LiveBackdrop({
    required this.shader,
    required this.link,
    required this.settings,
    required this.clipExpansion,
    required super.child,
  });

  final ui.FragmentShader shader;
  final GeometryRenderLink link;
  final LiquidGlassSettings settings;
  final EdgeInsets clipExpansion;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLiveBackdrop(
    renderShader: shader,
    devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    settings: settings,
    link: link,
    clipExpansion: clipExpansion,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderLiveBackdrop renderObject,
  ) {
    renderObject
      ..devicePixelRatio = MediaQuery.devicePixelRatioOf(context)
      ..link = link
      ..settings = settings
      ..clipExpansion = clipExpansion;
  }
}

class _RenderLiveBackdrop extends RenderLiquidGlassLayer {
  _RenderLiveBackdrop({
    required super.renderShader,
    required super.devicePixelRatio,
    required super.settings,
    required super.link,
    required super.clipExpansion,
  }) : super(shadows: const []);

  @override
  Matrix4 get matteTransform => getTransformTo(null);
}
