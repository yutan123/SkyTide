import 'package:flutter/material.dart';

import 'theme.dart';
import 'wallpaper_readability.dart';
import 'ui_components.dart' show FrostCard;

/// Use one surface per section; a row can include dependent controls beneath it.
class TideSettingsGroup extends StatelessWidget {
  const TideSettingsGroup({
    super.key,
    required this.rows,
    this.padding = const EdgeInsets.symmetric(vertical: 4),
    this.dividerInset = 16,
  });

  final List<Widget> rows;
  final EdgeInsetsGeometry padding;
  final double dividerInset;

  @override
  Widget build(BuildContext context) => TideSettingsSurface(
    padding: padding,
    child: Column(
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) TideSettingsDivider(inset: dividerInset),
          rows[i],
        ],
      ],
    ),
  );
}

/// Shared settings-only surface and switch styling; preserves the live lens.
class TideSettingsSurface extends StatelessWidget {
  const TideSettingsSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });
  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    return FrostCard(
      flat: true,
      radius: 24,
      padding: padding,
      child: Builder(
        builder: (context) {
          final base = Theme.of(context);
          return Theme(
            data: base.copyWith(
              listTileTheme: base.listTileTheme.copyWith(
                titleTextStyle: TextStyle(
                  fontFamily: 'TideFont',
                  fontSize: 16,
                  color: wallpaperRoleColor(context, theme.textStrong),
                ),
              ),
              switchTheme: base.switchTheme.copyWith(
                thumbColor: const WidgetStatePropertyAll(Colors.white),
                trackColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? theme.primary
                      : (theme.isDark
                            ? const Color(0xFF474A50)
                            : const Color(0xFFD0D3D9)),
                ),
                trackOutlineColor: const WidgetStatePropertyAll(
                  Colors.transparent,
                ),
                trackOutlineWidth: const WidgetStatePropertyAll(0),
              ),
            ),
            child: child,
          );
        },
      ),
    );
  }
}

class TideSettingsSectionHeader extends StatelessWidget {
  const TideSettingsSectionHeader(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 22, 16, 8),
    child: WallpaperText(
      title,
      secondary: true,
      style: TextStyle(
        fontFamily: 'TideFont',
        color: TideTheme.of(context).textWeak,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
    ),
  );
}

class TideSettingsDivider extends StatelessWidget {
  const TideSettingsDivider({super.key, this.inset = 0});

  final double inset;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    return Divider(
      height: 1,
      thickness: 0.8,
      indent: inset,
      endIndent: inset,
      color: wallpaperRoleColor(
        context,
        theme.textStrong,
      ).withValues(alpha: .18),
    );
  }
}

class TideSettingsDescription extends StatelessWidget {
  const TideSettingsDescription(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: WallpaperText(
      text,
      secondary: true,
      style: TextStyle(
        fontFamily: 'TideFont',
        color: TideTheme.of(context).textWeak,
        fontSize: 12,
        height: 1.35,
      ),
    ),
  );
}
