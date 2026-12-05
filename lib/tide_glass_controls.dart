import 'package:flutter/material.dart';

import 'theme.dart';
import 'tide_glass_tuning.dart';

class TideGlassControls extends StatelessWidget {
  const TideGlassControls({
    super.key,
    required this.tuning,
    required this.onChanged,
  });

  final TideGlassTuning tuning;
  final ValueChanged<TideGlassTuning> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final parameter in TideGlassParameter.values)
        TideGlassSlider(
          label: parameter.label,
          value: parameter.valueOf(tuning),
          min: parameter.min,
          max: parameter.max,
          onChanged: (value) => onChanged(parameter.update(tuning, value)),
        ),
    ],
  );
}

class TideGlassSlider extends StatelessWidget {
  const TideGlassSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String label;
  final double value, min, max;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Row(
      children: [
        SizedBox(width: 74, child: Text(label)),
        Expanded(
          child: Slider(
            key: ValueKey(label),
            value: value,
            min: min,
            max: max,
            activeColor: TideTheme.of(context).primary,
            semanticFormatterCallback: (value) =>
                '$label ${(value * 100).round()}%',
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 44,
          child: Text('${(value * 100).round()}%', textAlign: TextAlign.end),
        ),
      ],
    ),
  );
}
