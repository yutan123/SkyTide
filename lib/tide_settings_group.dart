import 'package:flutter/material.dart';

import 'theme.dart';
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
  Widget build(BuildContext context) => FrostCard(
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

class TideSettingsDivider extends StatelessWidget {
  const TideSettingsDivider({super.key, this.inset = 0});

  final double inset;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    return Divider(
      height: 1,
      thickness: 1 / MediaQuery.devicePixelRatioOf(context),
      indent: inset,
      endIndent: inset,
      color: theme.onGlassStrong.withValues(alpha: .18),
    );
  }
}

class TideSettingsDescription extends StatelessWidget {
  const TideSettingsDescription(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text(
      text,
      style: TextStyle(
        fontFamily: 'TideFont',
        color: TideTheme.of(context).onGlassWeak,
        fontSize: 13,
        height: 1.4,
      ),
    ),
  );
}
