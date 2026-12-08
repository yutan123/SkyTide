import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';
import 'wallpaper_readability.dart';

/// Full-width plugin toolbar, painted continuously behind the status bar.
class PluginPageScaffold extends StatelessWidget {
  const PluginPageScaffold({
    super.key,
    required this.title,
    required this.body,
    this.pageTopColor,
  });

  final String title;
  final Widget body;
  final Color? pageTopColor;

  @override
  Widget build(BuildContext context) => TideBackground(
    child: Builder(
      builder: (context) {
        final theme = TideTheme.of(context);
        final routeColor =
            WallpaperPalette.maybeOf(context)?.representative ??
            theme.pageBackground;
        final webColor = pageTopColor;
        final edge = webColor == null
            ? routeColor
            : Color.alphaBlend(webColor, routeColor);
        final top = Color.lerp(
          edge,
          edge.computeLuminance() < .18 ? Colors.black : Colors.white,
          .10,
        )!;
        final foreground = wallpaperForeground(
          theme.textStrong,
          top,
          target: 7,
        );
        final darkIcons = foreground.computeLuminance() < .18;
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            leading: const BackButton(),
            title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            titleTextStyle: TextStyle(
              color: foreground,
              fontFamily: 'TideFont',
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
            foregroundColor: foreground,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            shadowColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            systemOverlayStyle: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              systemStatusBarContrastEnforced: false,
              statusBarIconBrightness: darkIcons
                  ? Brightness.dark
                  : Brightness.light,
              statusBarBrightness: darkIcons
                  ? Brightness.light
                  : Brightness.dark,
            ),
            flexibleSpace: DecoratedBox(
              key: const ValueKey('plugin-toolbar-gradient'),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, .55, 1],
                  colors: [
                    top,
                    edge.withValues(alpha: .94),
                    // With no opaque web canvas, let the *actual* route
                    // wallpaper show at the join rather than painting a seam.
                    webColor ?? edge.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
          body: body,
        );
      },
    ),
  );
}
