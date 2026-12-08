import 'tide_glass_island.dart';
import 'ui_components.dart';
import 'tide_glass_tuning.dart';
import 'tide_glass_controls.dart';
import 'dart:io';
import 'dart:async';

import 'package:flutter/material.dart';

import 'tide_button_feedback.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'app_permissions.dart';
import 'chat_background_defaults.dart';
import 'db.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'theme.dart';
import 'main.dart' show JellyDock;
import 'ui_profile.dart' show GeneralSettingsPage;
import 'ui_space_square.dart' show SpacePage;

class GlobalBackgroundPage extends StatefulWidget {
  const GlobalBackgroundPage({super.key});

  @override
  State<GlobalBackgroundPage> createState() => _GlobalBackgroundPageState();
}

class _GlobalBackgroundPageState extends State<GlobalBackgroundPage> {
  late String _path;
  late double _opacity;
  late bool _enableLiquidGlass;
  late TideGlassTuning _glassTuning;
  bool _ready = false;
  bool _saving = false;

  Future<void> _pick() async {
    try {
      if (!await AppPermissions.photos(context, feature: '设置全局背景图')) {
        return;
      }
      final image = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1440,
        imageQuality: 82,
      );
      if (image == null) return;
      final documents = await getApplicationDocumentsDirectory();
      final directory = Directory('${documents.path}/global_backgrounds');
      await directory.create(recursive: true);
      // The picker may return a content URI without a useful extension.
      final extension = image.path.split('.').last.toLowerCase();
      final safeExtension = RegExp(r'^[a-z0-9]{2,5}$').hasMatch(extension)
          ? extension
          : 'jpg';
      final file = File(
        '${directory.path}/background_${DateTime.now().millisecondsSinceEpoch}.$safeExtension',
      );
      await File(image.path).copy(file.path);
      if (!mounted) return;
      await precacheImage(FileImage(file), context);
      if (mounted) setState(() => _path = file.path);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('无法选择背景图：$error')));
      }
    }
  }

  Future<void> _save(TideTheme theme) async {
    if (_saving) return;
    setState(() => _saving = true);
    final path = _path;
    try {
      final old = theme.globalBackground;
      await theme.setGlobalBackground(
        path,
        context: context,
        opacity: _opacity,
        enableLiquidGlass: _enableLiquidGlass,
        glassTuning: _glassTuning,
      );
      if (path.isNotEmpty && path != old) {
        final documents = await getApplicationDocumentsDirectory();
        final bots = await DBManager().queryBots();
        await copyGlobalToUnsetChatBackgrounds(
          sourcePath: path,
          botIds: bots.map((bot) => bot['id']?.toString() ?? ''),
          directory: Directory('${documents.path}/chat_backgrounds'),
          prefs: await SharedPreferences.getInstance(),
        );
      }
      // The candidate was precached before this page saves it; remove only the old
      // image after the new path has become the active theme value.
      if (old.isNotEmpty &&
          old != path &&
          old.contains('/global_backgrounds/')) {
        final file = File(old);
        if (await file.exists()) await file.delete();
      }
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('保存背景图失败：$error')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    if (!_ready) {
      _ready = true;
      _path = theme.globalBackground;
      _opacity = theme.globalBackgroundOpacity;
      _enableLiquidGlass = theme.enableLiquidGlass;
      _glassTuning = theme.glassTuning;
    }
    final hasImage = _path.isNotEmpty && File(_path).existsSync();
    return TideBackground(
      child: TideIslandScaffold(
        header: tidePageHeader(
          context,
          title: '全局背景图',
          actions: [
            IconButton(
              tooltip: '保存',
              onPressed: _saving ? null : () => _save(theme),
              icon: Icon(Icons.check_rounded, color: theme.primary),
            ),
          ],
        ),
        body: (topInset) => SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(top: topInset),
            child: Column(
              children: [
                Expanded(
                  flex: 5,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                    child: _BackgroundAppPreview(
                      theme: theme,
                      hasImage: hasImage,
                      path: _path,
                      opacity: _opacity,
                      enableLiquidGlass: _enableLiquidGlass,
                      glassTuning: _glassTuning,
                    ),
                  ),
                ),
                Expanded(
                  flex: 6,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                    children: [
                      _ControlSurface(
                        theme: theme,
                        hasImage: hasImage,
                        opacity: _opacity,
                        enableLiquidGlass: _enableLiquidGlass,
                        glassTuning: _glassTuning,
                        onPick: _pick,
                        onClear: () => setState(() => _path = ''),
                        onOpacityChanged: (value) =>
                            setState(() => _opacity = value),
                        onLiquidGlassChanged: (value) =>
                            setState(() => _enableLiquidGlass = value),
                        onGlassTuningChanged: (value) =>
                            setState(() => _glassTuning = value),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Renders a device-sized app scene, then scales the entire scene for display.
/// The actual app scenes share one draft theme and wallpaper preparation.
class _BackgroundAppPreview extends StatefulWidget {
  const _BackgroundAppPreview({
    required this.theme,
    required this.hasImage,
    required this.path,
    required this.opacity,
    required this.enableLiquidGlass,
    required this.glassTuning,
  });
  final TideTheme theme;
  final bool hasImage;
  final String path;
  final double opacity;
  final bool enableLiquidGlass;
  final TideGlassTuning glassTuning;
  @override
  State<_BackgroundAppPreview> createState() => _BackgroundAppPreviewState();
}

class _BackgroundAppPreviewState extends State<_BackgroundAppPreview> {
  final TideTheme _previewTheme = TideTheme();
  @override
  void initState() {
    super.initState();
    _updatePreview();
  }

  @override
  void didUpdateWidget(covariant _BackgroundAppPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updatePreview(
      warmImage:
          oldWidget.path != widget.path ||
          oldWidget.hasImage != widget.hasImage,
    );
  }

  void _updatePreview({bool warmImage = true}) {
    _previewTheme.configureBackgroundPreview(
      widget.theme,
      path: widget.hasImage ? widget.path : '',
      opacity: widget.opacity,
      enableLiquidGlass: widget.enableLiquidGlass,
      glassTuning: widget.glassTuning,
      notify: false,
    );
    if (warmImage) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_previewTheme.precacheGlobalBackground(context));
      });
    }
  }

  @override
  void dispose() {
    // Invalidate any pending image warm-up before disposing its notifier.
    _previewTheme.configureBackgroundPreview(
      widget.theme,
      path: '',
      opacity: widget.opacity,
      enableLiquidGlass: false,
      notify: false,
    );
    _previewTheme.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final previewMedia = media.copyWith(viewInsets: EdgeInsets.zero);
    return SkyTideThemeProvider(
      theme: _previewTheme,
      revision: (
        widget.path,
        widget.opacity,
        widget.enableLiquidGlass,
        widget.glassTuning,
      ),
      child: Row(
        children: [
          Expanded(
            child: _PreviewFrame(
              key: const ValueKey('wallpaper-space-preview'),
              media: previewMedia,
              child: TideBackground(
                child: Stack(
                  children: [
                    const Positioned.fill(child: SpacePage(previewOnly: true)),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: media.padding.bottom + 24,
                      child: JellyDock(currentIndex: 1, onTap: (_) {}),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _PreviewFrame(
              key: const ValueKey('wallpaper-settings-preview'),
              media: previewMedia,
              child: const GeneralSettingsPage(previewOnly: true),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewFrame extends StatelessWidget {
  const _PreviewFrame({super.key, required this.media, required this.child});

  final MediaQueryData media;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final outline = theme.isDark
        ? const Color(0xFFB0B8C5)
        : const Color(0xFF5D6676);
    return Center(
      child: AspectRatio(
        aspectRatio: media.size.aspectRatio,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: outline),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: RepaintBoundary(
              child: ExcludeSemantics(
                child: ExcludeFocus(
                  child: IgnorePointer(
                    child: FittedBox(
                      child: SizedBox.fromSize(
                        size: media.size,
                        child: MediaQuery(data: media, child: child),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ControlSurface extends StatelessWidget {
  const _ControlSurface({
    required this.theme,
    required this.hasImage,
    required this.opacity,
    required this.enableLiquidGlass,
    required this.glassTuning,
    required this.onPick,
    required this.onClear,
    required this.onOpacityChanged,
    required this.onLiquidGlassChanged,
    required this.onGlassTuningChanged,
  });

  final TideTheme theme;
  final bool hasImage;
  final double opacity;
  final bool enableLiquidGlass;
  final TideGlassTuning glassTuning;
  final VoidCallback onPick;
  final VoidCallback onClear;
  final ValueChanged<double> onOpacityChanged;
  final ValueChanged<bool> onLiquidGlassChanged;
  final ValueChanged<TideGlassTuning> onGlassTuningChanged;

  @override
  Widget build(BuildContext context) {
    return FrostCard(
      appearanceTarget: 'card.control',
      radius: 16,
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Icon(Icons.image_outlined, color: theme.primary),
            title: Text(hasImage ? '替换图片' : '选择图片'),
            onTap: onPick,
          ).withTidePress,
          if (hasImage)
            ListTile(
              leading: const Icon(
                Icons.delete_outline_rounded,
                color: Color(0xFFFF3B30),
              ),
              title: const Text('清除全局背景图'),
              onTap: onClear,
            ).withTidePress,
          SwitchListTile(
            secondary: Icon(Icons.blur_on_rounded, color: theme.primary),
            title: const Text('启用液态玻璃'),
            subtitle: const Text('只控制壁纸上的液态玻璃，不影响底部栏'),
            value: enableLiquidGlass,
            onChanged: (value) {
              TideHaptics.selection();
              onLiquidGlassChanged(value);
            },
          ),
          TideGlassSlider(
            label: '背景遮罩',
            value: opacity,
            min: .18,
            max: .70,
            onChanged: onOpacityChanged,
          ),
          if (enableLiquidGlass) ...[
            if (!hasImage)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Text('选择图片后可预览折射效果'),
              ),
            TideGlassControls(
              tuning: glassTuning,
              onChanged: onGlassTuningChanged,
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: () => onGlassTuningChanged(TideGlassTuning.defaults),
                child: const Text('恢复默认'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
