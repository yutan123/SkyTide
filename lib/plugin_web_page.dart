import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'plugin_coordinator.dart';
import 'plugin_package_files.dart';
import 'plugin_page_scaffold.dart';
import 'plugin_service.dart';
import 'plugin_system.dart';
import 'plugin_web_server.dart';

class PluginWebPage extends StatefulWidget {
  const PluginWebPage({super.key, required this.package});
  final TidePluginPackage package;
  @override
  State<PluginWebPage> createState() => _PluginWebPageState();
}

class _PluginWebPageState extends State<PluginWebPage> {
  // The web view owns its viewport. Deliver the complete touch sequence so
  // Chromium can scroll nested containers and handle horizontal gestures.
  static const _webGestures = <Factory<OneSequenceGestureRecognizer>>{
    Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
  };

  PluginWebServer? _server;
  WebViewController? _controller;
  String? _error;
  Color? _pageTopColor;
  int? _epoch;
  final _pending = <int>{};
  bool _ready = false;
  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _check() async {
    if (!mounted || _epoch != await PluginCoordinator.epoch(widget.package.id))
      throw StateError('插件界面已失效，请重新打开');
  }

  Future<void> _load() async {
    try {
      _epoch = await PluginCoordinator.epoch(widget.package.id);
      final server = PluginWebServer(
        PluginPackageFiles(widget.package.directory),
        widget.package.manifest['ui']['entry'] as String,
        _check,
      );
      _server = server;
      await server.start();
      if (!mounted) {
        await server.close();
        return;
      }
      final controller = WebViewController();
      _controller = controller;
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.addJavaScriptChannel(
        'TidePluginUI',
        onMessageReceived: (message) => unawaited(_action(message.message)),
      );
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            return request.isMainFrame && uri == server.url
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onPageFinished: (_) => unawaited(_pageFinished(controller)),
          onWebResourceError: (error) {
            if (mounted && error.isForMainFrame == true)
              setState(() => _error = error.description);
          },
        ),
      );
      await controller.setBackgroundColor(Colors.transparent);
      await controller.loadRequest(server.url);
      if (mounted) setState(() {});
    } catch (error) {
      await _server?.close();
      if (mounted) setState(() => _error = error.toString());
    }
  }

  // Approximate the first visible strip using CSS backgrounds only. Avoid
  // capturing the platform view or its content; images keep the CSS fallback.
  static const _samplePageTop = r'''
(() => {
  const c = document.createElement('canvas');
  c.width = c.height = 1;
  const pixel = c.getContext('2d');
  const samples = [.2, .5, .8].map(fraction => {
    pixel.clearRect(0, 0, 1, 1);
    const node = document.elementFromPoint(Math.floor(innerWidth * fraction),
      Math.floor(Math.min(14, (innerHeight - 1) / 2))) || document.body;
    const layers = [];
    for (let el = node; el; el = el.parentElement) layers.unshift(el);
    for (const el of layers) {
      if (el !== document.documentElement && el !== document.body &&
          el.getBoundingClientRect().width < innerWidth / 2) continue;
      pixel.fillStyle = getComputedStyle(el).backgroundColor;
      pixel.fillRect(0, 0, 1, 1);
    }
    return Array.from(pixel.getImageData(0, 0, 1, 1).data);
  });
  const tone = ([r,g,b,a]) => a * (54*r + 183*g + 19*b);
  samples.sort((a,b) => tone(a) - tone(b));
  return JSON.stringify(samples[1]);
})()
''';

  Future<void> _pageFinished(WebViewController controller) async {
    if (!mounted || controller != _controller) return;
    if (!_ready) setState(() => _ready = true);
    try {
      final result = await controller
          .runJavaScriptReturningResult(_samplePageTop)
          .timeout(const Duration(seconds: 1));
      // Android may return a JSON-quoted JS string; other platforms may
      // already have removed that outer encoding.
      Object? channels = result;
      for (var i = 0; i < 2 && channels is String; i++) {
        channels = jsonDecode(channels);
      }
      if (!mounted ||
          controller != _controller ||
          channels is! List ||
          channels.length != 4 ||
          channels.any((v) => v is! int || v < 0 || v > 255)) {
        return;
      }
      final color = Color.fromARGB(
        channels[3] as int,
        channels[0] as int,
        channels[1] as int,
        channels[2] as int,
      );
      if (_pageTopColor != color) setState(() => _pageTopColor = color);
    } catch (_) {
      // The toolbar can always use the app background without a sample.
    }
  }

  Future<void> _action(String raw) async {
    int? id;
    bool accepted = false;
    try {
      await _check();
      if (raw.length > 65536) throw const FormatException('网页请求超过 64 Ki 字符');
      final data = jsonDecode(raw);
      if (data is! Map || data['id'] is! int)
        throw const FormatException('网页请求格式错误');
      id = data['id'] as int;
      if (_pending.contains(id)) return;
      if (_pending.length >= 8) throw StateError('网页并发操作超过 8 个');
      final action = data['action'];
      if (action is! String ||
          !RegExp(r'^[a-zA-Z][a-zA-Z0-9_]{0,39}$').hasMatch(action) ||
          data['values'] is! Map)
        throw const FormatException('action 或 values 无效');
      _pending.add(id);
      accepted = true;
      final value = await PluginService.instance.uiAction(
        widget.package.id,
        action,
        Map<String, dynamic>.from(data['values'] as Map),
      );
      await _check();
      final encoded = jsonEncode(value);
      if (encoded.length > 65536) throw StateError('网页响应超过 64 Ki 字符');
      if (mounted)
        await _controller?.runJavaScript('__tideUIResolve($id,$encoded,null);');
    } catch (error) {
      if (id != null && mounted) {
        try {
          await _controller?.runJavaScript(
            '__tideUIResolve($id,null,${jsonEncode(error.toString())});',
          );
        } catch (_) {}
      }
    } finally {
      if (accepted) _pending.remove(id);
    }
  }

  @override
  void dispose() {
    unawaited(_server?.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PluginPageScaffold(
    title: widget.package.name,
    pageTopColor: _pageTopColor,
    body: _error != null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(_error!),
            ),
          )
        : Stack(
            fit: StackFit.expand,
            children: [
              if (_controller != null)
                WebViewWidget(
                  controller: _controller!,
                  gestureRecognizers: _webGestures,
                ),
              if (!_ready)
                const IgnorePointer(
                  child: Center(child: CircularProgressIndicator()),
                ),
            ],
          ),
  );
}
