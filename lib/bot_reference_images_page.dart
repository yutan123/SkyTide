import 'tide_appearance_surface.dart';
import 'tide_glass_island.dart';
import 'photo_image_provider.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'image_upload_format.dart';
import 'transfer_import_cache.dart';
import 'db.dart';
import 'theme.dart';
import 'wallpaper_readability.dart';

class BotReferenceImagesPage extends StatefulWidget {
  const BotReferenceImagesPage({super.key});
  @override
  State<BotReferenceImagesPage> createState() => _BotReferenceImagesPageState();
}

class _BotReferenceImagesPageState extends State<BotReferenceImagesPage> {
  List<Map<String, dynamic>>? _bots;
  final Map<String, String> _paths = {};
  final Set<String> _busy = {};
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = DBManager();
    final bots = await db.queryBots();
    for (final bot in bots) {
      final id = bot['id'].toString();
      _paths[id] = await db.getKV('bot_image_reference_$id') ?? '';
    }
    if (mounted) setState(() => _bots = bots);
  }

  void _error(String message) {
    if (mounted)
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _upload(String id) async {
    if (_busy.contains(id)) return;
    setState(() => _busy.add(id));
    File? saved;
    String? pickedSource;
    try {
      // Document providers do not require a resolvable MediaStore image URI.
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final picked = result.files.single;
      pickedSource = picked.path;
      if (picked.size > 20 * 1024 * 1024)
        throw const FormatException('图片不能超过 20 MB');
      final bytes =
          picked.bytes ??
          (picked.path == null ? null : await File(picked.path!).readAsBytes());
      if (bytes == null) throw const FormatException('无法读取所选图片，请先保存到本机再选择');
      // Validate decodability but preserve the original for the send-time switch.
      var displayBytes = bytes;
      if (picked.path != null) {
        try {
          final displayFile = await photoDisplayFile(picked.path!);
          if (displayFile.path != picked.path) {
            displayBytes = await displayFile.readAsBytes();
          }
        } catch (_) {
          // Document providers may supply bytes without a usable local path.
        }
      }
      final codec = await ui.instantiateImageCodec(displayBytes);
      try {
        final frame = await codec.getNextFrame();
        frame.image.dispose();
      } finally {
        codec.dispose();
      }
      final image = bytes;
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory('${dir.path}/bot_reference_images');
      await folder.create(recursive: true);
      saved = File(
        '${folder.path}/${DateTime.now().microsecondsSinceEpoch}.${imageUploadExtension(imageUploadMime(image))}',
      );
      await saved.writeAsBytes(image, flush: true);
      await DBManager().setKV('bot_image_reference_$id', saved.path);
      if (mounted) setState(() => _paths[id] = saved!.path);
      saved = null;
    } on FormatException catch (error) {
      _error('上传失败：${error.message}');
    } on PlatformException catch (error) {
      debugPrint('Reference image picker failed: $error');
      _error('无法读取所选图片，请将图片保存到本机后重试');
    } catch (error, stack) {
      debugPrint('Reference image upload failed: $error\n$stack');
      _error('图片读取或保存失败，请选择本机的 JPG、PNG 或 WebP 图片重试');
    } finally {
      if (saved != null) {
        try {
          if (await saved.exists()) await saved.delete();
        } catch (error) {
          debugPrint('Reference image cleanup failed: $error');
        }
      }
      if (pickedSource != null) {
        try {
          await removePickedImportCopy(
            pickedSource,
            await getTemporaryDirectory(),
          );
        } catch (error) {
          debugPrint('Picked reference image cleanup failed: $error');
        }
      }
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  /// 全屏查看参考图，支持双指缩放，点击任意处关闭。
  void _preview(String id, String path, String title) {
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.black.withValues(alpha: .92),
        transitionDuration: const Duration(milliseconds: 280),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (context, animation, _) => FadeTransition(
          opacity: animation,
          child: GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: SafeArea(
                child: Stack(
                  children: [
                    Center(
                      child: InteractiveViewer(
                        minScale: 1,
                        maxScale: 5,
                        child: Hero(
                          tag: 'bot_reference_$id',
                          child: Image(
                            image: photoImageProvider(path),
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => const Text(
                              '图片已失效',
                              style: TextStyle(color: Colors.white70),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 20,
                      right: 20,
                      top: 12,
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _remove(String id) async {
    if (_busy.contains(id)) return;
    setState(() => _busy.add(id));
    try {
      await DBManager().setKV('bot_image_reference_$id', '');
      if (mounted) setState(() => _paths[id] = '');
    } catch (_) {
      _error('移除失败，请重试');
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    return TideBackground(
      child: TideIslandScaffold(
        header: tidePageHeader(context, title: '生图参考图'),
        body: (topInset) => _bots == null
            ? Center(child: CircularProgressIndicator(color: theme.primary))
            : _bots!.isEmpty
            ? Center(
                child: WallpaperText(
                  '暂无机器人',
                  style: TextStyle(color: theme.onBackgroundWeak),
                  secondary: true,
                ),
              )
            : ListView.separated(
                padding: EdgeInsets.fromLTRB(16, topInset + 12, 16, 24),
                itemCount: _bots!.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final bot = _bots![index];
                  final id = bot['id'].toString();
                  final path = _paths[id] ?? '';
                  final busy = _busy.contains(id);
                  return TideDecoratedCard(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: theme.divider),
                    ),
                    child: Row(
                      children: [
                        GestureDetector(
                          onTap: path.isEmpty
                              ? null
                              : () => _preview(
                                  id,
                                  path,
                                  bot['name']?.toString() ?? '参考图',
                                ),
                          child: Hero(
                            tag: 'bot_reference_$id',
                            child: Container(
                              width: 52,
                              height: 52,
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color: theme.surfaceVariant,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: path.isEmpty
                                  ? Center(
                                      child: WallpaperText(
                                        '空',
                                        style: TextStyle(
                                          color: theme.textWeak,
                                          fontSize: 13,
                                        ),
                                        secondary: true,
                                      ),
                                    )
                                  : Image(
                                      image: photoImageProvider(path),
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => Center(
                                        child: WallpaperText(
                                          '失效',
                                          style: TextStyle(
                                            color: theme.textWeak,
                                            fontSize: 12,
                                          ),
                                          secondary: true,
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: WallpaperText(
                            bot['name']?.toString() ?? '机器人',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: theme.onGlassStrong,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: theme.primary,
                            backgroundColor: theme.primary.withValues(
                              alpha: .1,
                            ),
                            minimumSize: const Size(56, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: busy ? null : () => _upload(id),
                          child: busy
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: theme.primary,
                                  ),
                                )
                              : Text(path.isEmpty ? '上传' : '更换'),
                        ),
                        if (path.isNotEmpty)
                          PopupMenuButton<String>(
                            enabled: !busy,
                            tooltip: '更多操作',
                            color: theme.surface,
                            icon: Icon(
                              Icons.more_vert,
                              color: theme.iconMuted,
                              size: 20,
                            ),
                            onSelected: (_) => _remove(id),
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'remove',
                                child: WallpaperText(
                                  '移除参考图',
                                  style: TextStyle(color: theme.textStrong),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}
