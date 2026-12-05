import 'dart:convert';

enum TideGlassParameter {
  blur('模糊', 0, 5),
  thickness('厚度', .4, 1.8),
  refraction('折射', 0, 1.6),
  highlight('边缘高光', 0, 1.5);

  const TideGlassParameter(this.label, this.min, this.max);
  final String label;
  final double min, max;

  double valueOf(TideGlassTuning tuning) => switch (this) {
    blur => tuning.blur,
    thickness => tuning.thickness,
    refraction => tuning.refraction,
    highlight => tuning.highlight,
  };

  TideGlassTuning update(TideGlassTuning tuning, double value) =>
      switch (this) {
        blur => tuning.copyWith(blur: value),
        thickness => tuning.copyWith(thickness: value),
        refraction => tuning.copyWith(refraction: value),
        highlight => tuning.copyWith(highlight: value),
      };

  double read(Object? value) =>
      value is num && value.isFinite ? value.toDouble().clamp(min, max) : 1;
}

/// Multipliers preserve the original tuning of each lens preset at 100%.
class TideGlassTuning {
  const TideGlassTuning({
    this.blur = 1,
    this.thickness = 1,
    this.refraction = 1,
    this.highlight = 1,
  });

  static const defaults = TideGlassTuning();
  static const storageKey = 'global_liquid_glass_tuning';
  final double blur;
  final double thickness;
  final double refraction;
  final double highlight;

  factory TideGlassTuning.fromJson(Map<String, dynamic> value) =>
      TideGlassTuning(
        blur: TideGlassParameter.blur.read(value['blur']),
        thickness: TideGlassParameter.thickness.read(value['thickness']),
        refraction: TideGlassParameter.refraction.read(value['refraction']),
        highlight: TideGlassParameter.highlight.read(value['highlight']),
      );

  factory TideGlassTuning.decode(String? source) {
    try {
      final value = source == null ? null : jsonDecode(source);
      if (value is Map<String, dynamic>) {
        return TideGlassTuning.fromJson(value);
      }
    } on FormatException {
      // Ignore damaged or obsolete settings.
    }
    return defaults;
  }

  Map<String, double> toJson() => {
    for (final parameter in TideGlassParameter.values)
      parameter.name: parameter.valueOf(this),
  };

  String encode() => jsonEncode(toJson());

  TideGlassTuning copyWith({
    double? blur,
    double? thickness,
    double? refraction,
    double? highlight,
  }) => TideGlassTuning(
    blur: TideGlassParameter.blur.read(blur ?? this.blur),
    thickness: TideGlassParameter.thickness.read(thickness ?? this.thickness),
    refraction: TideGlassParameter.refraction.read(
      refraction ?? this.refraction,
    ),
    highlight: TideGlassParameter.highlight.read(highlight ?? this.highlight),
  );
}
