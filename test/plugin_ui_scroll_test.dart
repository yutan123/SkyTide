import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/plugin_system.dart';
import 'package:skytide/plugin_ui_page.dart';
import 'package:skytide/theme.dart';
import 'package:webview_flutter/webview_flutter.dart';
// The platform interface supplies the test double for the native WebView.
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart'
    as platform;

class _WebPlatform extends platform.WebViewPlatform {
  final _delegates = <_Delegate>[];

  @override
  platform.PlatformWebViewController createPlatformWebViewController(
    platform.PlatformWebViewControllerCreationParams params,
  ) => _Controller(params);

  @override
  platform.PlatformWebViewWidget createPlatformWebViewWidget(
    platform.PlatformWebViewWidgetCreationParams params,
  ) => _WebWidget(params);

  @override
  platform.PlatformNavigationDelegate createPlatformNavigationDelegate(
    platform.PlatformNavigationDelegateCreationParams params,
  ) {
    final delegate = _Delegate(params);
    _delegates.add(delegate);
    return delegate;
  }
}

class _Controller extends platform.PlatformWebViewController {
  _Controller(super.params) : super.implementation();

  @override
  Future<void> setJavaScriptMode(platform.JavaScriptMode mode) async {}
  @override
  Future<void> addJavaScriptChannel(
    platform.JavaScriptChannelParams params,
  ) async {}
  @override
  Future<void> setPlatformNavigationDelegate(
    platform.PlatformNavigationDelegate delegate,
  ) async {}
  @override
  Future<void> setBackgroundColor(Color color) async {}
  @override
  Future<void> loadRequest(platform.LoadRequestParams params) async {}
  @override
  Future<Object> runJavaScriptReturningResult(String javaScript) async =>
      jsonEncode('[23,46,70,255]');
}

class _WebWidget extends platform.PlatformWebViewWidget {
  _WebWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const Listener(
    behavior: HitTestBehavior.opaque,
    child: SizedBox.expand(),
  );
}

class _Delegate extends platform.PlatformNavigationDelegate {
  _Delegate(super.params) : super.implementation();
  late final platform.PageEventCallback finish;

  @override
  Future<void> setOnNavigationRequest(
    platform.NavigationRequestCallback callback,
  ) async {}
  @override
  Future<void> setOnPageFinished(platform.PageEventCallback callback) async {
    finish = callback;
  }

  @override
  Future<void> setOnWebResourceError(
    platform.WebResourceErrorCallback callback,
  ) async {}
}

class _MessagingTheme extends TideTheme {
  @override
  bool get usesMessagingLayout => true;
}

const _statusBar = 24.0;

Widget _app(TideTheme theme, TidePluginPackage package) => SkyTideThemeProvider(
  theme: theme,
  child: MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(padding: const EdgeInsets.only(top: _statusBar)),
      child: child!,
    ),
    home: Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => PluginUiPage(package: package)),
        ),
        child: const Text('打开插件'),
      ),
    ),
  ),
);

void main() {
  testWidgets('declarative plugin scrolls to content below the viewport', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync(
      'skytide-declarative-ui',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    File('${directory.path}/ui.json').writeAsStringSync(
      jsonEncode({
        'type': 'column',
        'children': [
          for (var i = 0; i < 30; i++) {'type': 'text', 'text': '第 $i 行'},
          {'type': 'text', 'text': '页面底部'},
        ],
      }),
    );
    final package = TidePluginPackage({
      'id': 'skytide.scroll',
      'name': '声明式界面',
      'ui': {'entry': 'ui.json'},
    }, directory);
    final theme = _MessagingTheme();
    addTearDown(theme.dispose);
    await tester.pumpWidget(_app(theme, package));
    await tester.tap(find.text('打开插件'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    for (var i = 0; i < 30 && find.text('第 0 行').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    final header = find.byType(AppBar);
    final title = find.text('声明式界面');
    final back = find.byType(BackButton);
    expect(header, findsOneWidget);
    expect(
      tester.widget<AppBar>(header).systemOverlayStyle!.statusBarColor,
      Colors.transparent,
    );
    expect(tester.getTopLeft(_gradient).dy, 0);
    expect(_toolbarGradient(tester).colors.last.a, 0);
    final titleTop = tester.getTopLeft(title).dy;
    final backTop = tester.getTopLeft(back).dy;
    expect(
      tester.getTopLeft(find.byType(SingleChildScrollView)).dy,
      tester.getBottomLeft(header).dy,
    );
    expect(
      tester.getTopLeft(find.text('第 0 行')).dy,
      greaterThan(tester.getBottomLeft(header).dy),
    );
    expect(find.text('第 0 行').hitTestable(), findsOneWidget);
    expect(find.text('页面底部').hitTestable(), findsNothing);
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -550),
    );
    await tester.pumpAndSettle();
    expect(find.text('页面底部').hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(title).dy, closeTo(titleTop, .01));
    expect(tester.getTopLeft(back).dy, closeTo(backTop, .01));
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.text('打开插件'), findsOneWidget);
    expect(header, findsNothing);
  });

  testWidgets(
    'web toolbar blends into the sampled page and preserves gestures',
    (tester) async {
      final previous = platform.WebViewPlatform.instance;
      final platformDouble = _WebPlatform();
      platform.WebViewPlatform.instance = platformDouble;
      // In a widget test there is normally no registered native platform.
      if (previous != null)
        addTearDown(() => platform.WebViewPlatform.instance = previous);
      final directory = Directory.systemTemp.createTempSync('skytide-web-ui');
      addTearDown(() => directory.deleteSync(recursive: true));
      final package = TidePluginPackage({
        'id': 'skytide.scroll',
        'name': '网页界面',
        'ui': {'type': 'web', 'entry': 'index.html'},
      }, directory);
      final web = find.byType(WebViewWidget);
      final theme = _MessagingTheme();
      addTearDown(theme.dispose);
      await tester.pumpWidget(_app(theme, package));
      await tester.tap(find.text('打开插件'));
      await tester.runAsync(() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        for (var i = 0; i < 30 && web.evaluate().isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
        final widget = tester.widget<WebViewWidget>(web);
        expect(
          widget.gestureRecognizers.map((factory) => factory.type),
          contains(EagerGestureRecognizer),
        );
        final overlay = find.ancestor(
          of: find.byType(CircularProgressIndicator),
          matching: find.byWidgetPredicate(
            (widget) => widget is IgnorePointer && widget.ignoring,
          ),
        );
        expect(overlay, findsWidgets);
        expect(
          tester.getSize(web).width,
          tester.getSize(find.byType(Scaffold)).width,
        );
        expect(find.byType(SingleChildScrollView), findsNothing);
        final header = find.byType(AppBar);
        expect(header, findsOneWidget);
        expect(find.text('网页界面'), findsOneWidget);
        final initialStyle = tester.widget<AppBar>(header).systemOverlayStyle!;
        expect(initialStyle.statusBarColor, Colors.transparent);
        expect(initialStyle.systemStatusBarContrastEnforced, false);
        expect(tester.getTopLeft(_gradient).dy, 0);
        expect(
          tester.getTopLeft(find.byType(BackButton)).dy,
          greaterThanOrEqualTo(_statusBar),
        );
        expect(tester.getTopLeft(web).dy, tester.getBottomLeft(header).dy);
        final webSurface = find.descendant(
          of: web,
          matching: find.byType(Listener),
        );
        expect(
          webSurface.hitTestable(at: const Alignment(.9, -.95)),
          findsOneWidget,
        );
        expect(_toolbarGradient(tester).colors.last.a, 0);
        platformDouble._delegates.single.finish('index.html');
        await Future<void>.delayed(Duration.zero);
        await tester.pump();
        final colors = _toolbarGradient(tester).colors;
        expect(colors.last, const Color(0xff172e46));
        expect(colors.first, isNot(colors.last));
        expect(
          tester
              .widget<AppBar>(header)
              .systemOverlayStyle!
              .statusBarIconBrightness,
          Brightness.light,
        );
      });
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('打开插件'), findsOneWidget);
      expect(web, findsNothing);
    },
  );
}

final _gradient = find.byKey(const ValueKey('plugin-toolbar-gradient'));

LinearGradient _toolbarGradient(WidgetTester tester) =>
    (tester.widget<DecoratedBox>(_gradient).decoration as BoxDecoration)
            .gradient!
        as LinearGradient;
