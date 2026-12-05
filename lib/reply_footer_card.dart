import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'db.dart';
import 'plugin_coordinator.dart';
import 'plugin_package_files.dart';
import 'plugin_service.dart';
import 'plugin_system.dart';
import 'plugin_web_server.dart';
import 'reply_display_metadata.dart';
import 'theme.dart';
import 'tide_appearance_surface.dart';
import 'wallpaper_readability.dart';

Color replyFooterColor(String? hex, Color fallback) => hex == null
    ? fallback
    : Color(0xff000000 | int.parse(hex.substring(1), radix: 16));

class ChatReplyFooterCard extends StatelessWidget {
  const ChatReplyFooterCard({
    super.key,
    required this.card,
    required this.botId,
    required this.scrollController,
  });

  final ReplyFooterCard card;
  final String botId;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = (card.width ?? constraints.maxWidth)
          .clamp(0.0, constraints.maxWidth)
          .toDouble();
      final fallback = _NativeReplyFooterCard(
        card: card,
        fixedHeight: card.height != null,
      );
      // The web page draws its own background and shape. There is no forced
      // native surface behind a transparent HTML document.
      return SizedBox(
        width: width,
        height: card.height,
        child: card.isWeb && Platform.isAndroid
            ? _VisibleWebFooter(
                card: card,
                botId: botId,
                scrollController: scrollController,
                fallback: fallback,
              )
            : fallback,
      );
    },
  );
}

class _NativeReplyFooterCard extends StatelessWidget {
  const _NativeReplyFooterCard({required this.card, required this.fixedHeight});
  final ReplyFooterCard card;
  final bool fixedHeight;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final color = replyFooterColor(card.color, theme.textStrong);
    final local = LocalWallpaperReadability.of(context);
    final shadows = local || theme.hasGlobalBackground
        ? wallpaperTextHalo(color)
        : null;
    final fill = card.transparent
        ? Colors.transparent
        : theme.textWeak.withValues(alpha: .10);
    final body = Text(
      card.text,
      maxLines: fixedHeight ? 2 : 12,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: color,
        shadows: shadows,
        fontSize: 12,
        fontFamily: 'TideFont',
      ),
    );
    final decoration = BoxDecoration(
      color: card.transparent
          ? fill
          : Color.alphaBlend(
              theme.readableWallpaperTint(
                color,
                fill: fill,
                localWallpaper: local,
              ),
              fill,
            ),
      borderRadius: BorderRadius.circular(12),
    );
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (card.title case final String title)
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  shadows: shadows,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFamily: 'TideFont',
                ),
              ),
            ),
          if (card.text.isNotEmpty) Flexible(child: body),
        ],
      ),
    );
    return card.transparent
        ? DecoratedBox(decoration: decoration, child: content)
        : TideDecoratedCard(decoration: decoration, child: content);
  }
}

/// ListView builds a cache area outside the viewport. Do not create Chromium
/// instances for those rows. Leaving the viewport also releases their servers.
class _VisibleWebFooter extends StatefulWidget {
  const _VisibleWebFooter({
    required this.card,
    required this.botId,
    required this.scrollController,
    required this.fallback,
  });
  final ReplyFooterCard card;
  final String botId;
  final ScrollController scrollController;
  final Widget fallback;

  @override
  State<_VisibleWebFooter> createState() => _VisibleWebFooterState();
}

class _VisibleWebFooterState extends State<_VisibleWebFooter>
    with WidgetsBindingObserver {
  bool _visible = false;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.scrollController.addListener(_checkAfterLayout);
  }

  @override
  void didChangeMetrics() => _checkAfterLayout();

  void _checkAfterLayout() {
    if (!mounted || _scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      final box = context.findRenderObject();
      final Object? viewport = box == null
          ? null
          : RenderAbstractViewport.maybeOf(box);
      final visible =
          box is RenderBox &&
          box.attached &&
          box.hasSize &&
          viewport is RenderBox &&
          viewport.hasSize &&
          (box.localToGlobal(Offset.zero, ancestor: viewport) & box.size)
              .overlaps(Offset.zero & viewport.size);
      if (visible != _visible) setState(() => _visible = visible);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    widget.scrollController.removeListener(_checkAfterLayout);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _checkAfterLayout();
    return _visible
        ? _WebFooter(
            card: widget.card,
            botId: widget.botId,
            fallback: widget.fallback,
          )
        : widget.fallback;
  }
}

class _WebFooter extends StatefulWidget {
  const _WebFooter({
    required this.card,
    required this.botId,
    required this.fallback,
  });
  final ReplyFooterCard card;
  final String botId;
  final Widget fallback;

  @override
  State<_WebFooter> createState() => _WebFooterState();
}

class _WebFooterState extends State<_WebFooter> {
  PluginWebServer? _server;
  WebViewController? _controller;
  Timer? _deadline;
  late final VoidCallback _unlisten;
  bool _ready = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _unlisten = PluginCoordinator.listen((id, _) {
      if (id == widget.card.pluginId) _fail();
    });
    _deadline = Timer(const Duration(seconds: 8), _fail);
    unawaited(_load());
  }

  void _fail() {
    if (!mounted || _failed) return;
    _deadline?.cancel();
    final server = _server;
    _server = null;
    unawaited(server?.close());
    setState(() {
      _failed = true;
      _controller = null;
    });
  }

  Future<void> _load() async {
    PluginWebServer? server;
    try {
      final card = widget.card;
      final epoch = await PluginCoordinator.epoch(card.pluginId);
      Future<void> check() async {
        if (!mounted ||
            _failed ||
            epoch != await PluginCoordinator.epoch(card.pluginId)) {
          throw StateError('插件卡片已失效');
        }
      }

      final db = await DBManager().database;
      final installed = await db.query(
        'plugins',
        where: 'id = ? AND enabled = 1',
        whereArgs: [card.pluginId],
        limit: 1,
      );
      if (installed.isEmpty ||
          !await PluginService.instance.allowsBot(
            card.pluginId,
            widget.botId,
          )) {
        throw StateError('插件未启用');
      }
      final pack = await PluginSystem.instance.packageFor(installed.single);
      if (pack.version != card.pluginVersion ||
          !(pack.manifest['permissions'] as List? ?? []).contains(
            'chat.reply.footer',
          ) ||
          !(pack.manifest['hooks'] as List? ?? []).contains(
            'chat.reply.footer',
          )) {
        throw StateError('插件卡片所属版本已变更');
      }
      await check();
      final files = PluginPackageFiles(pack.directory);
      await files.file(card.entry);
      final page = PluginWebServer(
        files,
        card.entry,
        check,
        inlineDataJson: card.webData,
      );
      server = page;
      _server = page;
      await page.start();
      await check();
      final url = page.url;
      final controller = WebViewController();
      final android = controller.platform;
      if (android is AndroidWebViewController) {
        await android.setAllowFileAccess(false);
        await android.setAllowContentAccess(false);
      }
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setBackgroundColor(Colors.transparent);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) =>
              request.isMainFrame && Uri.tryParse(request.url) == url
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onPageFinished: (loaded) {
            if (!mounted || _failed || Uri.tryParse(loaded) != url) return;
            _deadline?.cancel();
            setState(() => _ready = true);
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true) _fail();
          },
          onHttpError: (error) {
            if (error.request?.uri == url) _fail();
          },
        ),
      );
      await check();
      await controller.loadRequest(url);
      if (mounted && !_failed) setState(() => _controller = controller);
    } catch (_) {
      await server?.close();
      _fail();
    }
  }

  @override
  void dispose() {
    _deadline?.cancel();
    _unlisten();
    unawaited(_server?.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.fallback;
    Widget web = WebViewWidget(controller: controller);
    if (!widget.card.transparent) {
      web = ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ColoredBox(
          color: TideTheme.of(context).textWeak.withValues(alpha: .10),
          child: web,
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!_ready) widget.fallback,
        // No eager recognizer: the parent chat can still scroll or long-press.
        web,
      ],
    );
  }
}
