import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// Full-width plugin toolbar, painted continuously behind the status bar.
class PluginPageScaffold extends StatelessWidget {
  const PluginPageScaffold({
    super.key,
    required this.title,
    required this.body,
  });

  final String title;
  final Widget body;

  @override
  Widget build(BuildContext context) => TideBackground(
    child: Builder(
      builder: (context) {
        final theme = TideTheme.of(context);
        final background = (theme.isWechat ? theme.wechatBar : theme.surface)
            .withValues(alpha: 1);
        final foreground = theme.textStrong;
        final darkIcons =
            ThemeData.estimateBrightnessForColor(background) ==
            Brightness.light;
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
            backgroundColor: background,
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
          ),
          body: body,
        );
      },
    ),
  );
}
