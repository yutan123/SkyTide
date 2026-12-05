import 'chat_look.dart';
import 'plugin_interface_theme.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'db.dart';
import 'tide_live_page_transition.dart';
import 'tide_glass_tuning.dart';
import 'wallpaper_readability.dart';

// Keep route transitions transparent so the app-wide background remains
// visible while pages fade or move. Material's default surface scrim would
// otherwise briefly cover it on both push and pop.
const tidePageTransitionsTheme = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: PredictiveBackPageTransitionsBuilder(
      fallbackColor: Colors.transparent,
    ),
    TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
    TargetPlatform.windows: ZoomPageTransitionsBuilder(
      backgroundColor: Colors.transparent,
    ),
    TargetPlatform.linux: ZoomPageTransitionsBuilder(
      backgroundColor: Colors.transparent,
    ),
    TargetPlatform.fuchsia: FadeForwardsPageTransitionsBuilder(
      backgroundColor: Colors.transparent,
    ),
  },
);

const tideLiveGlassPageTransitionsTheme = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: TideLivePageTransition(androidPredictiveBack: true),
    TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
    TargetPlatform.windows: TideLivePageTransition(),
    TargetPlatform.linux: TideLivePageTransition(),
    TargetPlatform.fuchsia: TideLivePageTransition(),
  },
);

// ================= 全局主题系统 =================
// 每个主题含日/夜两套主色，夜间更沉静、更护眼。
class TideBackground extends StatefulWidget {
  const TideBackground({
    super.key,
    required this.child,
    this.backgroundPath,
    this.opacity,
    this.excludeGlobalBackground = false,
  });

  final Widget child;
  final String? backgroundPath;
  final double? opacity;
  final bool excludeGlobalBackground;

  @override
  State<TideBackground> createState() => _TideBackgroundState();
}

class _TideBackgroundState extends State<TideBackground> {
  static final Map<String, ImageProvider> _imageCache = {};
  static String _lastGlobalPath = '';
  static ImageProvider? _lastGlobalImage;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final useGlobalBackground =
        theme.hasGlobalBackground && !widget.excludeGlobalBackground;
    final path =
        widget.backgroundPath ??
        (useGlobalBackground ? theme.globalBackground : '');

    ImageProvider? image;
    if (widget.backgroundPath != null) {
      // 聊天背景优先，使用缓存
      final cachePath = widget.backgroundPath!;
      if (_imageCache.containsKey(cachePath)) {
        image = _imageCache[cachePath];
      } else {
        image = FileImage(File(cachePath));
        _imageCache[cachePath] = image;
      }
    } else if (useGlobalBackground) {
      // 全局背景使用主题提供的 ImageProvider，避免重复创建
      if (theme.globalBackground == _lastGlobalPath &&
          _lastGlobalImage != null) {
        image = _lastGlobalImage;
      } else {
        image = theme.globalBackgroundImage;
        _lastGlobalPath = theme.globalBackground;
        _lastGlobalImage = image;
      }
    }

    final hasImage =
        image != null &&
        theme.isGlobalBackgroundReady &&
        (path.isEmpty || File(path).existsSync());

    final scrimOpacity = widget.opacity ?? theme.effectiveBackgroundOpacity;
    final scrim = theme.isWechat && !theme.useLiquidGlass
        ? theme.pageBackground.withValues(
            alpha: (.65 + scrimOpacity * .45).clamp(.70, .97),
          )
        : Colors.black.withValues(alpha: scrimOpacity);

    // Use a single RepaintBoundary for the background stack to ensure
    // BackdropFilter in child widgets can reference it correctly during animations
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: hasImage
              ? RepaintBoundary(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image(
                        image: image,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (_, __, ___) =>
                            ColoredBox(color: theme.pageBackground),
                      ),
                      IgnorePointer(child: ColoredBox(color: scrim)),
                    ],
                  ),
                )
              : ColoredBox(color: theme.pageBackground),
        ),
        // Keep the foreground mounted while the background is restored.
        widget.child,
      ],
    );
  }
}

class TideTheme extends ChangeNotifier {
  PluginInterfaceTheme? _pluginTheme;
  String? _pluginThemeRoot;
  String? _pluginThemeRevision;

  String? get appearanceRoot => _pluginThemeRoot;
  String? get appearanceRevision => _pluginThemeRevision;

  void setPluginAppearance(
    PluginInterfaceTheme? theme,
    String? root,
    String? revision,
  ) {
    if (revision == _pluginThemeRevision && root == _pluginThemeRoot) return;
    _pluginTheme = theme;
    _pluginThemeRoot = root;
    _pluginThemeRevision = revision;
    notifyListeners();
  }

  Color? appearanceColor(String key) {
    final color = _pluginTheme?.color(key, isDark);
    return color == null ? null : Color(color);
  }

  PluginSurfaceStyle? appearanceSurface(String target, String material) =>
      _pluginTheme?.surface(target, material, isDark);

  static const int _maxBackgroundBytes = 12 * 1024 * 1024;
  static const int _maxBackgroundPixels = 12 * 1000 * 1000;
  // 薄荷绿是产品默认主题；其他颜色仅在用户主动选择后使用。
  String _name = 'mint';
  String _interfaceTheme = 'default';
  ChatLook _savedChatLook = ChatLook.defaults;
  ChatLook _appliedChatLook = ChatLook.defaults;
  ChatLook get savedChatLook => _savedChatLook;
  ChatLook get chatLook =>
      usesMessagingLayout ? ChatLook.defaults : _appliedChatLook;
  String get interfaceTheme => _interfaceTheme;
  bool get isWechat => _interfaceTheme == 'wechat';
  bool get isQq => _interfaceTheme == 'qq';
  bool get isTelegram => _interfaceTheme == 'telegram';
  bool get usesMessagingLayout => isWechat || isQq || isTelegram;
  Color get wechatBar =>
      isDark ? const Color(0xFF191919) : const Color(0xFFEDEDED);
  Color get wechatOutgoing =>
      appearanceColor('bubbleUser') ??
      (isDark ? const Color(0xFF3EB575) : const Color(0xFF95EC69));

  Future<void> setInterfaceTheme(String value) async {
    if (!const {'default', 'wechat', 'qq', 'telegram'}.contains(value)) return;
    await DBManager().insertKV('interface_theme', value);
    _interfaceTheme = value;
    notifyListeners();
  }

  Future<void> saveChatLookDraft(ChatLook look) async {
    await DBManager().insertKV(ChatLook.draftStorageKey, look.encode());
    _savedChatLook = look;
  }

  Future<void> applyChatLook(ChatLook look) async {
    await DBManager().applySkyTideChatLook(look);
    _savedChatLook = look;
    _appliedChatLook = look;
    _interfaceTheme = 'default';
    notifyListeners();
  }

  void configureChatLookPreview(TideTheme source, ChatLook look) {
    configureBackgroundPreview(
      source,
      path: source.globalBackground,
      opacity: source.globalBackgroundOpacity,
      enableLiquidGlass: source.enableLiquidGlass,
      notify: false,
    );
    _interfaceTheme = 'default';
    _savedChatLook = look;
    _appliedChatLook = look;
    _pluginTheme = source._pluginTheme;
    _pluginThemeRoot = source._pluginThemeRoot;
    _pluginThemeRevision = source._pluginThemeRevision;
  }

  ThemeMode _mode = ThemeMode.system; // 跟随系统，用户可手动切日/夜
  bool _manualMode = false;
  Color _primary = const Color(0xFF5FAF8A);
  Color _primaryLight = const Color(0xFF9CD4BC);
  String _globalBackground = '';
  FileImage? _globalBackgroundImage;
  String _configuredBackgroundPath = '';
  double _configuredDevicePixelRatio = 0;
  Size _configuredSize = Size.zero;
  bool _globalBackgroundReady = false;
  // Backgrounds saved before this marker predate the guarded image pipeline.
  // They are discarded at the next launch so an old malformed file cannot crash
  // the renderer before the user can remove it.
  static const _globalBackgroundSafetyKey = DBManager.globalBackgroundSafetyKey;
  double _globalBackgroundOpacity = 0.38;
  bool _enableLiquidGlass = true;
  TideGlassTuning _glassTuning = TideGlassTuning.defaults;
  Future<bool>? _backgroundPreparation;
  String _backgroundPreparationPath = '';
  Size _backgroundPreparationSize = Size.zero;
  double _backgroundPreparationDpr = 0;
  final Map<_BackgroundRegion, List<Color>> _backgroundLightness = {};
  final _wallpaperTints = <(Color, Color, Color, bool, bool, double), Color>{};
  final _wallpaperForegrounds = <(_BackgroundRegion, Color, Color), Color>{};

  Color get primary =>
      appearanceColor('primary') ??
      (isTelegram
          ? const Color(0xFF12B86A)
          : isQq
          ? const Color(0xFF0099FF)
          : isWechat
          ? const Color(0xFF07C160)
          : _primary);
  Color get primaryLight =>
      appearanceColor('primaryLight') ??
      (isTelegram
          ? const Color(0xFF71D4A4)
          : isQq
          ? const Color(0xFF73C8FF)
          : isWechat
          ? const Color(0xFF38CD7F)
          : _primaryLight);
  Color get chatBackgroundPrimary =>
      appearanceColor('primary') ?? (isQq ? _primary : primary);
  Color get chatBackgroundAccent =>
      appearanceColor('primaryLight') ?? (isQq ? _primaryLight : primaryLight);
  String get name => _name;
  ThemeMode get mode => _mode;
  bool get hasManualMode => _manualMode;
  String get globalBackground => _globalBackground;
  ImageProvider<Object>? get globalBackgroundImage => _globalBackgroundImage;
  bool get isGlobalBackgroundReady => _globalBackgroundReady;
  double get globalBackgroundOpacity => _globalBackgroundOpacity;
  bool get hasGlobalBackground => _globalBackground.isNotEmpty;
  bool get enableLiquidGlass => _enableLiquidGlass;
  TideGlassTuning get glassTuning => _glassTuning;
  bool get useLiquidGlass => hasGlobalBackground && enableLiquidGlass;

  /// Dock refraction does not require a wallpaper, but honors the global switch.
  bool get useDockLiquidGlass => enableLiquidGlass && !usesMessagingLayout;

  void _setGlobalBackgroundImage(String path) {
    _configuredBackgroundPath = '';
    _configuredDevicePixelRatio = 0;
    _configuredSize = Size.zero;
    _backgroundPreparation = null;
    _backgroundPreparationPath = '';
    _backgroundPreparationSize = Size.zero;
    _backgroundPreparationDpr = 0;
    _backgroundLightness.clear();
    _wallpaperTints.clear();
    _wallpaperForegrounds.clear();
    if (path.isEmpty) {
      _globalBackgroundImage = null;
      _globalBackgroundReady = true;
      return;
    }
    _globalBackgroundImage = FileImage(File(path));
    // The renderer can show a validated FileImage immediately. Preparation only
    // warms the cache and samples contrast; it must never gate the background.
    _globalBackgroundReady = true;
  }

  /// Updates an isolated preview without writing preferences or the live theme.
  void configureBackgroundPreview(
    TideTheme source, {
    required String path,
    required double opacity,
    required bool enableLiquidGlass,
    TideGlassTuning? glassTuning,
    bool notify = true,
  }) {
    _glassTuning = glassTuning ?? source.glassTuning;
    _interfaceTheme = source._interfaceTheme;
    _name = source._name;
    _mode = source._mode;
    _manualMode = source._manualMode;
    _primary = source._primary;
    _primaryLight = source._primaryLight;
    if (_globalBackground != path) {
      _globalBackground = path;
      _setGlobalBackgroundImage(path);
      if (path == source.globalBackground) {
        _backgroundLightness.addAll(source._backgroundLightness);
      }
    }
    _globalBackgroundOpacity = opacity.clamp(.18, .70);
    _enableLiquidGlass = enableLiquidGlass;
    if (notify) notifyListeners();
  }

  ImageConfiguration _imageConfiguration(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    return createLocalImageConfiguration(context, size: media?.size);
  }

  Future<bool> _isSafeBackgroundFile(String path) async {
    try {
      final file = File(path);
      if (!await file.exists()) return false;
      final byteLength = await file.length();
      if (byteLength <= 0 || byteLength > _maxBackgroundBytes) return false;

      final codec = await ui.instantiateImageCodec(
        await file.readAsBytes(),
        targetWidth: 2048,
        targetHeight: 2048,
      );
      try {
        final frame = await codec.getNextFrame();
        try {
          return frame.image.width * frame.image.height <= _maxBackgroundPixels;
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } catch (_) {
      return false;
    }
  }

  Future<void> _clearPersistedBackground(DBManager db) async {
    _globalBackground = '';
    _setGlobalBackgroundImage('');
    _backgroundLightness.clear();
    await db.insertKV('global_background_image', '');
    await db.insertKV(_globalBackgroundSafetyKey, '');
  }

  Future<bool> precacheGlobalBackground(BuildContext context) {
    final path = _globalBackground;
    final image = _globalBackgroundImage;
    if (path.isEmpty || image == null) return Future.value(false);

    final media = MediaQuery.maybeOf(context);
    final size = media?.size ?? Size.zero;
    final dpr = media?.devicePixelRatio ?? View.of(context).devicePixelRatio;
    if (_configuredBackgroundPath == path &&
        _configuredDevicePixelRatio == dpr &&
        _configuredSize == size) {
      return Future.value(true);
    }
    if (_backgroundPreparation != null &&
        _backgroundPreparationPath == path &&
        _backgroundPreparationSize == size &&
        _backgroundPreparationDpr == dpr) {
      return _backgroundPreparation!;
    }

    _backgroundPreparationPath = path;
    _backgroundPreparationSize = size;
    _backgroundPreparationDpr = dpr;
    late final Future<bool> preparation;
    preparation = _prepareGlobalBackground(
      path: path,
      image: image,
      context: context,
      size: size,
      dpr: dpr,
    );
    _backgroundPreparation = preparation;
    unawaited(
      preparation.whenComplete(() {
        if (identical(_backgroundPreparation, preparation)) {
          _backgroundPreparation = null;
        }
      }),
    );
    return preparation;
  }

  Future<bool> _prepareGlobalBackground({
    required String path,
    required ImageProvider<Object> image,
    required BuildContext context,
    required Size size,
    required double dpr,
  }) async {
    try {
      await precacheImage(image, context, size: size);
      final stream = image.resolve(_imageConfiguration(context));
      final ready = Completer<ImageInfo>();
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (info, _) {
          stream.removeListener(listener);
          if (!ready.isCompleted) {
            ready.complete(info);
          } else {
            info.dispose();
          }
        },
        onError: (_, __) {
          stream.removeListener(listener);
          if (!ready.isCompleted) {
            ready.completeError(StateError('背景图片解码失败'));
          }
        },
      );
      stream.addListener(listener);
      final samples = await _sampleBackground(await ready.future, size);
      if (path != _globalBackground ||
          !identical(image, _globalBackgroundImage) ||
          _backgroundPreparationSize != size ||
          _backgroundPreparationDpr != dpr) {
        return false;
      }
      _applyWallpaperSamples(samples);
      _configuredBackgroundPath = path;
      _configuredDevicePixelRatio = dpr;
      _configuredSize = size;
      notifyListeners();
      return true;
    } catch (_) {
      // This is a cache warm-up failure, not a reason to mutate persistence.
      // A new selection is already decoded before it becomes active.
      return false;
    }
  }

  Future<Map<_BackgroundRegion, List<Color>>> _sampleBackground(
    ImageInfo frame,
    Size? viewport,
  ) async {
    try {
      return await _sampleBackgroundImage(frame.image, viewport);
    } finally {
      frame.dispose();
    }
  }

  Future<Map<_BackgroundRegion, List<Color>>> _sampleBackgroundImage(
    ui.Image image,
    Size? viewport,
  ) async {
    // Read a small rendered thumbnail rather than allocating a full RGBA copy of
    // a potentially multi-megapixel camera image on the UI image pipeline.
    const sampleSize = 48;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()..filterQuality = FilterQuality.low;
    final source = Size(image.width.toDouble(), image.height.toDouble());
    final crop = viewport == null || viewport.isEmpty
        ? source
        : applyBoxFit(BoxFit.cover, source, viewport).source;
    canvas.drawImageRect(
      image,
      Alignment.center.inscribe(crop, Offset.zero & source),
      const Rect.fromLTWH(0, 0, 48, 48),
      paint,
    );
    final picture = recorder.endRecording();
    ui.Image? thumbnail;
    try {
      thumbnail = await picture.toImage(sampleSize, sampleSize);
      final bytes = await thumbnail.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (bytes == null) return const {};
      final result = <_BackgroundRegion, List<Color>>{};
      final samples = <_BackgroundRegion, Rect>{
        _BackgroundRegion.header: const Rect.fromLTWH(.15, 0, .7, .18),
        _BackgroundRegion.content: const Rect.fromLTWH(.1, .25, .8, .5),
        _BackgroundRegion.footer: const Rect.fromLTWH(.15, .78, .7, .2),
      };
      for (final entry in samples.entries) {
        final colors = <Color>[];
        for (var y = 0; y < 5; y++) {
          for (var x = 0; x < 5; x++) {
            final px =
                ((entry.value.left + entry.value.width * (x / 4)) *
                        (sampleSize - 1))
                    .round()
                    .clamp(0, sampleSize - 1)
                    .toInt();
            final py =
                ((entry.value.top + entry.value.height * (y / 4)) *
                        (sampleSize - 1))
                    .round()
                    .clamp(0, sampleSize - 1)
                    .toInt();
            final offset = (py * sampleSize + px) * 4;
            colors.add(
              Color.alphaBlend(
                Color.fromARGB(
                  bytes.getUint8(offset + 3),
                  bytes.getUint8(offset),
                  bytes.getUint8(offset + 1),
                  bytes.getUint8(offset + 2),
                ),
                pageBackground,
              ),
            );
          }
        }
        result[entry.key] = List.unmodifiable(colors);
      }
      return result;
    } finally {
      thumbnail?.dispose();
      picture.dispose();
    }
  }

  void _applyWallpaperSamples(Map<_BackgroundRegion, List<Color>> samples) {
    _wallpaperTints.clear();
    _wallpaperForegrounds.clear();
    _backgroundLightness
      ..clear()
      ..addAll(samples);
  }

  Color get wallpaperScrim => isWechat && !useLiquidGlass
      ? pageBackground.withValues(
          alpha: (.65 + effectiveBackgroundOpacity * .45).clamp(.70, .97),
        )
      : Colors.black.withValues(alpha: effectiveBackgroundOpacity);

  Color _onBackgroundFor(_BackgroundRegion region, {bool weak = false}) {
    final token = weak ? 'textWeak' : 'textStrong';
    final base = weak ? textWeak : textStrong;
    if (!hasGlobalBackground || appearanceColor(token) != null) return base;
    final samples = _backgroundLightness[region];
    if (samples == null || samples.isEmpty) return base;
    final scrim = wallpaperScrim;
    final key = (region, base, scrim);
    final cached = _wallpaperForegrounds[key];
    if (cached != null) return cached;
    if (_wallpaperForegrounds.length >= 64) _wallpaperForegrounds.clear();
    return _wallpaperForegrounds[key] = _foregroundForSamples(
      base,
      scrim,
      samples,
    );
  }

  Color _foregroundForSamples(Color base, Color scrim, List<Color> samples) {
    var darkest = Colors.white;
    var brightest = Colors.black;
    var minLuminance = 1.0;
    var maxLuminance = 0.0;
    for (final sample in samples) {
      final color = Color.alphaBlend(scrim, sample);
      final luminance = color.computeLuminance();
      if (luminance < minLuminance) {
        darkest = color;
        minLuminance = luminance;
      }
      if (luminance > maxLuminance) {
        brightest = color;
        maxLuminance = luminance;
      }
    }
    // Mixed backgrounds keep their theme foreground; shared surfaces provide
    // a local tint or a halo instead of oscillating between black and white.
    if (minLuminance >= .35) return wallpaperForeground(base, darkest);
    if (maxLuminance <= .11) return wallpaperForeground(base, brightest);
    return base;
  }

  Color readableWallpaperTint(
    Color foreground, {
    Color fill = Colors.transparent,
    bool header = false,
    bool localWallpaper = false,
    double target = 4.5,
  }) {
    if (fill.a >= 1 || (!hasGlobalBackground && !localWallpaper)) {
      return Colors.transparent;
    }
    final scrim = wallpaperScrim;
    final key = (foreground, fill, scrim, header, localWallpaper, target);
    if (_wallpaperTints.length >= 128) _wallpaperTints.clear();
    return _wallpaperTints.putIfAbsent(key, () {
      final samples = localWallpaper
          ? wallpaperUnknownBackdrop
          : (_backgroundLightness[header
                        ? _BackgroundRegion.header
                        : _BackgroundRegion.content] ??
                    wallpaperUnknownBackdrop)
                .map((color) => Color.alphaBlend(scrim, color));
      return wallpaperLocalTint(
        foreground,
        samples.map((color) => Color.alphaBlend(fill, color)).toList(),
        target: target,
      );
    });
  }

  Color get onBackgroundStrong => _onBackgroundFor(_BackgroundRegion.content);
  Color get onBackgroundWeak =>
      _onBackgroundFor(_BackgroundRegion.content, weak: true);
  Color get onBackgroundIcon => onBackgroundStrong;
  Color get backgroundScrim =>
      Colors.black.withValues(alpha: effectiveBackgroundOpacity);

  bool get isDark {
    final brightness =
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    if (_mode == ThemeMode.system) return brightness == Brightness.dark;
    return _mode == ThemeMode.dark;
  }

  LinearGradient get primaryGradient =>
      LinearGradient(colors: [primary, primaryLight]);
  Color get pageBackground =>
      appearanceColor('pageBackground') ??
      (isTelegram
          ? (isDark ? const Color(0xFF17212B) : const Color(0xFFF1F1F3))
          : isQq
          ? (isDark ? const Color(0xFF18191D) : const Color(0xFFF0F0F2))
          : isWechat
          ? (isDark ? const Color(0xFF111111) : const Color(0xFFEDEDED))
          : (isDark ? const Color(0xFF151820) : const Color(0xFFF3F5FA)));
  Color get bgColor =>
      hasGlobalBackground ? Colors.transparent : pageBackground;
  Color get backgroundOverlayColor =>
      appearanceColor('backgroundOverlay') ??
      (isDark ? const Color(0xFF06080C) : const Color(0xFF101216));
  double get effectiveBackgroundOpacity {
    if (!hasGlobalBackground) return 0;
    final readabilityFloor = isDark ? 0.24 : 0.18;
    return _globalBackgroundOpacity < readabilityFloor
        ? readabilityFloor
        : _globalBackgroundOpacity;
  }

  double get backgroundScrimOpacity => effectiveBackgroundOpacity;

  Color get surface =>
      appearanceColor('surface') ??
      (isWechat
          ? (isDark ? const Color(0xFF1F1F1F) : Colors.white)
          : (isDark ? const Color(0xFF20242C) : const Color(0xFFFFFFFF)));
  Color get surfaceVariant =>
      appearanceColor('surfaceVariant') ??
      (isWechat
          ? (isDark ? const Color(0xFF292929) : const Color(0xFFF7F7F7))
          : (isDark ? const Color(0xFF2B303A) : const Color(0xFFE9EDF5)));
  Color get glass =>
      appearanceColor('glass') ??
      (isDark ? const Color(0xE01D222B) : const Color(0xC9FFFFFF));

  // Night surfaces stay neutral graphite so theme accents and image content remain distinct.

  // 文字主色
  Color get textStrong =>
      appearanceColor('textStrong') ??
      (isDark ? const Color(0xFFECEDF0) : const Color(0xFF1C1C1E));
  Color get textWeak {
    final custom = appearanceColor('textWeak');
    if (custom != null) return custom;
    final base = isDark ? const Color(0xFF8A8F98) : const Color(0xFF636366);
    if (!hasGlobalBackground) return base;
    final preferred = Color.lerp(base, textStrong, .18)!;
    return wallpaperForeground(preferred, surface);
  }

  // 更弱的文字/图标色
  Color get textFaint =>
      appearanceColor('textFaint') ??
      (isDark ? const Color(0xFF5A5F68) : const Color(0xFFC7C7CC));
  Color get inputHintOnBackground => hasGlobalBackground ? textWeak : textFaint;
  // 分割线
  Color get divider =>
      appearanceColor('divider') ??
      (isDark ? const Color(0x22FFFFFF) : const Color(0x14000000));
  // 边框
  Color get border =>
      appearanceColor('border') ??
      (isDark ? const Color(0x33FFFFFF) : const Color(0x1A000000));
  // 图标弱色
  Color get iconMuted =>
      appearanceColor('iconMuted') ??
      (isDark ? const Color(0xFF9AA1A9) : const Color(0xFF8E8E93));
  // AI/次要气泡底色（日间浅白、夜间深灰）
  Color get bubbleAi =>
      appearanceColor('bubbleAi') ??
      (isDark ? const Color(0xFF292E38) : const Color(0xFFFFFFFF));

  // 次要按钮底色（取消、次级操作）
  Color get buttonSecondary =>
      appearanceColor('buttonSecondary') ??
      (isDark ? const Color(0xFF33363E) : const Color(0xFFE8E8F0));

  // 主题配色：主色 + 亮色 + 中文名 + 深色底主色（护眼） + 深色亮色
  static const _themes = {
    'rose': {
      'name': '玫瑰粉',
      'light': [Color(0xFFD98C94), Color(0xFFE8B8BE)],
      'dark': [Color(0xFFD98A92), Color(0xFFB0707A)],
    },
    'aurora': {
      'name': '极光蓝',
      'light': [Color(0xFF6C8CD5), Color(0xFFA7BEE8)],
      'dark': [Color(0xFF7D9BE0), Color(0xFF5A7499)],
    },
    'lavender': {
      'name': '薰衣草',
      'light': [Color(0xFF9B8AC4), Color(0xFFC5B8E0)],
      'dark': [Color(0xFFA79ACD), Color(0xFF7C6FA3)],
    },
    'sky': {
      'name': '雾霾蓝',
      'light': [Color(0xFF5D9BC5), Color(0xFF9CC5E3)],
      'dark': [Color(0xFF6FA9D2), Color(0xFF4A7DA0)],
    },
    'mint': {
      'name': '薄荷绿',
      'light': [Color(0xFF5FAF8A), Color(0xFF9CD4BC)],
      'dark': [Color(0xFF6BB996), Color(0xFF4A8F72)],
    },
    'peach': {
      'name': '蜜桃橙',
      'light': [Color(0xFFE39A6B), Color(0xFFF0C4A0)],
      'dark': [Color(0xFFE8A678), Color(0xFFB97D50)],
    },
    'plum': {
      'name': '梅子紫',
      'light': [Color(0xFF8E74B4), Color(0xFFB7A6D6)],
      'dark': [Color(0xFF9A80C0), Color(0xFF6E5895)],
    },
    'teal': {
      'name': '青瓷绿',
      'light': [Color(0xFF4FA79C), Color(0xFF92CFC8)],
      'dark': [Color(0xFF59B3A8), Color(0xFF3E857C)],
    },
    'sunset': {
      'name': '落日橙',
      'light': [Color(0xFFE06A5A), Color(0xFFF2A79A)],
      'dark': [Color(0xFFE87668), Color(0xFFB4554A)],
    },
    'ocean': {
      'name': '深海蓝',
      'light': [Color(0xFF3E7CB1), Color(0xFF7FAFDB)],
      'dark': [Color(0xFF4C8EC4), Color(0xFF33658A)],
    },
    'pinkg': {
      'name': '樱花粉',
      'light': [Color(0xFFE07A9A), Color(0xFFF0B3C6)],
      'dark': [Color(0xFFE886A4), Color(0xFFB55A78)],
    },
    'night': {
      'name': '午夜紫',
      'light': [Color(0xFF6B5FAE), Color(0xFF9D92D0)],
      'dark': [Color(0xFF786BC0), Color(0xFF524A86)],
    },
  };

  static List<Map<String, String>> get themeOptions => _themes.entries
      .map((e) => {'id': e.key, 'name': (e.value['name']!) as String})
      .toList();

  Future<void> loadFromDB() async {
    try {
      final db = DBManager();
      final settings = await db.readStartupAppearance().timeout(
        const Duration(seconds: 5),
      );
      final style = settings['interface_theme'];
      _appliedChatLook = ChatLook.decode(settings[ChatLook.storageKey]);
      final draft = settings[ChatLook.draftStorageKey];
      _savedChatLook = draft == null
          ? _appliedChatLook
          : ChatLook.decode(draft);
      _interfaceTheme = const {'wechat', 'qq', 'telegram'}.contains(style)
          ? style!
          : 'default';
      final name = settings['theme_color'];
      if (name != null && _themes.containsKey(name)) {
        _name = name;
        _applyColors();
      }
      // 读取日夜模式
      final modeStr = settings['theme_mode'];
      if (modeStr != null) {
        if (modeStr == 'system') {
          _mode = ThemeMode.system;
          _manualMode = false;
        } else if (modeStr == 'light') {
          _mode = ThemeMode.light;
          _manualMode = true;
        } else if (modeStr == 'dark') {
          _mode = ThemeMode.dark;
          _manualMode = true;
        }
      }
      // A background becomes eligible only after the guarded save pipeline marks
      // it safe. This also recovers installs that saved a bad image before that
      // pipeline existed, without rendering it during startup.
      final globalBackground = settings['global_background_image'];
      final backgroundIsSafe = settings[_globalBackgroundSafetyKey];
      if (globalBackground != null && globalBackground.isNotEmpty) {
        final isSafe =
            backgroundIsSafe == 'true' &&
            await _isSafeBackgroundFile(globalBackground);
        if (isSafe) {
          _globalBackground = globalBackground;
          _setGlobalBackgroundImage(globalBackground);
        } else {
          await _clearPersistedBackground(db);
        }
      }
      _globalBackgroundOpacity =
          (double.tryParse(settings['global_background_opacity'] ?? '') ??
                  _globalBackgroundOpacity)
              .clamp(0.18, 0.70);
      final enableLiquidGlass = settings['enable_liquid_glass'];
      _enableLiquidGlass = enableLiquidGlass != 'false';
      _glassTuning = TideGlassTuning.decode(
        settings[TideGlassTuning.storageKey],
      );
    } catch (error) {
      debugPrint('[theme] using defaults after database load failure: $error');
    }
    notifyListeners();
  }

  void _applyColors() {
    final t = _themes[_name]!;
    final dark = isDark;
    final palette = ((dark ? t['dark'] : t['light'])! as List<Object>)
        .cast<Color>();
    _primary = palette[0];
    _primaryLight = palette[1];
  }

  Future<void> setTheme(String name) async {
    if (!_themes.containsKey(name)) return;
    _name = name;
    _applyColors();
    await DBManager().insertKV('theme_color', name);
    notifyListeners();
  }

  // 切换日夜：system->light->dark->system
  Future<String> cycleMode() async {
    if (_mode == ThemeMode.system) {
      _mode = ThemeMode.light;
      _manualMode = true;
    } else if (_mode == ThemeMode.light) {
      _mode = ThemeMode.dark;
      _manualMode = true;
    } else {
      _mode = ThemeMode.system;
      _manualMode = false;
    }
    _applyColors();
    await DBManager().insertKV(
      'theme_mode',
      _mode == ThemeMode.dark
          ? 'dark'
          : (_mode == ThemeMode.light ? 'light' : 'system'),
    );
    notifyListeners();
    return _mode == ThemeMode.dark
        ? 'dark'
        : (_mode == ThemeMode.light ? 'light' : 'system');
  }

  void applySystemBrightness() {
    _applyColors();
    notifyListeners();
  }

  Future<void> setGlobalBackground(
    String path, {
    required BuildContext context,
    double? opacity,
    bool? enableLiquidGlass,
    TideGlassTuning? glassTuning,
  }) async {
    final nextOpacity = opacity == null
        ? _globalBackgroundOpacity
        : opacity.clamp(0.18, 0.70);
    final nextEnableLiquidGlass = enableLiquidGlass ?? _enableLiquidGlass;
    final nextGlassTuning = (glassTuning ?? _glassTuning).copyWith();

    Future<void> persistAppearance() async {
      await DBManager().saveGlobalBackgroundAppearance(
        path: path,
        opacity: nextOpacity,
        enableLiquidGlass: nextEnableLiquidGlass,
        tuning: nextGlassTuning,
      );
      _globalBackgroundOpacity = nextOpacity;
      _enableLiquidGlass = nextEnableLiquidGlass;
      _glassTuning = nextGlassTuning;
    }

    if (path.isEmpty) {
      await persistAppearance();
      _globalBackground = '';
      _setGlobalBackgroundImage('');
      notifyListeners();
      return;
    }
    if (!await _isSafeBackgroundFile(path)) {
      throw StateError('背景图片过大或无法安全解码');
    }

    final candidate = FileImage(File(path));
    try {
      // Decode before making the selection live. This keeps a bad image from
      // causing every rebuilt screen to retry its decoder.
      final viewport = MediaQuery.maybeSizeOf(context);
      await precacheImage(candidate, context, size: viewport);
      final stream = candidate.resolve(_imageConfiguration(context));
      final ready = Completer<ImageInfo>();
      late final ImageStreamListener listener;
      listener = ImageStreamListener(
        (info, __) {
          stream.removeListener(listener);
          if (!ready.isCompleted) {
            ready.complete(info);
          } else {
            info.dispose();
          }
        },
        onError: (_, __) {
          stream.removeListener(listener);
          if (!ready.isCompleted) {
            ready.completeError(StateError('背景图片解码失败'));
          }
        },
      );
      stream.addListener(listener);
      final frame = await ready.future.timeout(
        const Duration(seconds: 12),
        onTimeout: () {
          stream.removeListener(listener);
          throw TimeoutException('背景图片解码超时');
        },
      );
      final samples = await _sampleBackground(frame, viewport);

      await persistAppearance();
      _globalBackground = path;
      _setGlobalBackgroundImage(path);
      _globalBackgroundImage = candidate;
      _applyWallpaperSamples(samples);
      notifyListeners();
      unawaited(precacheGlobalBackground(context));
    } catch (_) {
      // Nothing has been persisted or made active until a candidate decodes.
      rethrow;
    }
  }

  /// Restores the shipped mint palette and system appearance.
  Future<void> restoreDefaults() async {
    _name = 'mint';
    _mode = ThemeMode.system;
    _manualMode = false;
    _globalBackground = '';
    _setGlobalBackgroundImage('');
    _globalBackgroundOpacity = 0.38;
    _enableLiquidGlass = true;
    _glassTuning = TideGlassTuning.defaults;
    _applyColors();
    await DBManager().insertKV('theme_color', _name);
    await DBManager().insertKV('theme_mode', 'system');
    await DBManager().saveGlobalBackgroundAppearance(
      path: '',
      opacity: _globalBackgroundOpacity,
      enableLiquidGlass: _enableLiquidGlass,
      tuning: _glassTuning,
    );
    notifyListeners();
  }

  static TideTheme of(BuildContext context, {bool listen = true}) {
    return listen
        ? SkyTideThemeProvider.of(context)
        : (context
                  .dependOnInheritedWidgetOfExactType<_TideThemeWidget>()
                  ?.theme ??
              TideTheme());
  }
}

enum _BackgroundRegion { header, content, footer }

class _TideThemeWidget extends InheritedNotifier<TideTheme> {
  const _TideThemeWidget({
    required this.theme,
    required this.revision,
    required super.child,
  }) : super(notifier: theme);
  final TideTheme theme;
  final Object? revision;

  @override
  bool updateShouldNotify(_TideThemeWidget oldWidget) =>
      super.updateShouldNotify(oldWidget) || revision != oldWidget.revision;
}

class SkyTideThemeProvider extends StatelessWidget {
  final TideTheme theme;
  final Widget child;

  /// Lets a preview publish a synchronous snapshot without notifying during build.
  final Object? revision;

  const SkyTideThemeProvider({
    super.key,
    required this.theme,
    required this.child,
    this.revision,
  });
  static TideTheme of(BuildContext context) {
    final w = context.dependOnInheritedWidgetOfExactType<_TideThemeWidget>();
    return w?.theme ?? TideTheme();
  }

  @override
  Widget build(BuildContext context) =>
      _TideThemeWidget(theme: theme, revision: revision, child: child);
}
