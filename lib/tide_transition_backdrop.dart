import 'package:flutter/material.dart';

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
