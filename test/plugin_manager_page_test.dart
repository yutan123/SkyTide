import 'package:skytide/tide_appearance_surface.dart';
import 'package:skytide/tide_live_glass.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skytide/builtin_platform_editor.dart';
import 'package:skytide/db.dart';
import 'package:skytide/plugin_failure_store.dart';
import 'package:skytide/plugin_manager_page.dart';
import 'package:skytide/plugin_market.dart';
import 'package:skytide/plugin_system.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_button_feedback.dart';
import 'package:skytide/tide_glass_island.dart';

import 'package:skytide/wallpaper_readability.dart';

import 'support/sqlite_bridge.dart';

class _DarkWallpaperTheme extends TideTheme {
  _DarkWallpaperTheme(this.image);

  final ImageProvider<Object> image;

  @override
  bool get hasGlobalBackground => true;

  @override
  bool get isGlobalBackgroundReady => true;

  @override
  bool get enableLiquidGlass => true;

  @override
  ImageProvider<Object> get globalBackgroundImage => image;

  @override
  late final WallpaperPalette wallpaperPalette = WallpaperPalette(
    samples: const [Colors.black],
    scrim: Colors.transparent,
    background: Colors.black,
    primary: textStrong,
    secondary: textWeak,
  );
}

Future<void> _installFixture(
  String id,
  bool enabled, {
  String description = '普通插件',
}) async {
  final manifest = {
    'id': id,
    'name': id,
    'author': 'Fixture',
    'version': '1.0.0',
  };
  final row = <String, dynamic>{
    ...manifest,
    'description': description,
    'manifest_json': jsonEncode(manifest),
    'enabled': enabled ? 1 : 0,
    'updated_at': DateTime.now().millisecondsSinceEpoch,
  };
  await (await PluginSystem.instance.packageFor(row)).directory.create();
  await DBManager().savePlugin(row);
}

void main() {
  testWidgets(
    'plugin tabs and market search collapse, and search results paginate',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SharedPreferences.setMockInitialValues({});
      final bytes = await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawPaint(Paint()..color = Colors.black);
        final picture = recorder.endRecording();
        final image = await picture.toImage(1, 1);
        final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        image.dispose();
        picture.dispose();
        return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      });
      final theme = _DarkWallpaperTheme(MemoryImage(bytes!));
      addTearDown(theme.dispose);
      final market = PluginMarket.instance;
      final sqlite = SqliteBridge();
      await tester.runAsync(() async {
        await sqlite.open();
        addTearDown(sqlite.close);
        for (var i = 0; i < 8; i++) {
          await _installFixture(
            'test.tab-$i',
            false,
            description: i == 7 ? '   ' : '普通插件',
          );
        }
        await DBManager().setKV(
          'plugin_market_index',
          jsonEncode({
            'plugins': [
              for (var i = 0; i < 23; i++)
                {
                  'id': 'skytide-tab-$i',
                  'name': 'Market entry $i',
                  'author': 'Fixture',
                  'description': i < 10 ? 'exact batch' : 'Fixture',
                  'repository': 'https://github.com/example/plugin',
                  'version': '1.0.0',
                  'commit': 'a' * 40,
                },
            ],
          }),
        );
        final previousPlugins = market.plugins;
        final previousIndex = market.hasIndex;
        final previousError = market.error;
        market.hasIndex = false;
        addTearDown(() {
          market.plugins = previousPlugins;
          market.hasIndex = previousIndex;
          market.error = previousError;
        });
        await tester.pumpWidget(
          SkyTideThemeProvider(
            theme: theme,
            child: const MaterialApp(home: PluginManagerPage()),
          ),
        );
        await market.refresh();
      });
      final list = find.byType(ListView);
      for (var i = 0; i < 100 && list.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      final toggle = find.byTooltip('展开插件切换');
      final installedLabel = find.text('插件列表');
      final marketLabel = find.text('插件市场');

      void expectLegibleTabs(Finder selected, Finder unselected) {
        Color ink(Finder label) =>
            DefaultTextStyle.of(tester.element(label)).style.color!;
        final track = Color.alphaBlend(
          theme.surfaceVariant.withValues(alpha: .65),
          Colors.black,
        );
        expect(
          wallpaperContrast(ink(selected), theme.surface),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          wallpaperContrast(ink(unselected), track),
          greaterThanOrEqualTo(4.5),
        );
      }

      Color? dotColor(int index) =>
          (tester
                      .widget<Container>(
                        find.byKey(ValueKey('plugin-tab-dot-$index')),
                      )
                      .decoration
                  as BoxDecoration)
              .color;
      Future<void> swipeUp() async {
        await tester.drag(list, const Offset(0, -145));
        await tester.pumpAndSettle();
      }

      ScrollPosition scrollPosition() => tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first,
          )
          .position;

      Future<void> returnToTop(ScrollPosition position) async {
        position.jumpTo(20);
        await tester.pumpAndSettle();
        expect(toggle, findsOneWidget);
        await tester.drag(list, const Offset(0, 40));
        await tester.pumpAndSettle();
        expect(position.pixels, position.minScrollExtent);
        expect(toggle, findsNothing);
      }

      expect(installedLabel.hitTestable(), findsOneWidget);
      expectLegibleTabs(installedLabel, marketLabel);
      expect(find.text('暂无介绍'), findsNothing);
      expect(find.text('普通插件'), findsWidgets);
      await tester.tap(find.text('test.tab-7'));
      await tester.pumpAndSettle();
      expect(find.text('插件介绍'), findsNothing);
      expect(find.text('ID  test.tab-7'), findsOneWidget);
      await tester.tap(find.byTooltip('关闭详情'));
      await tester.pumpAndSettle();
      await tester.drag(list, const Offset(0, 35));
      await tester.pumpAndSettle();
      expect(toggle, findsNothing);

      await tester.drag(list, const Offset(0, -145));
      await tester.pump();
      final dot = find.byKey(const ValueKey('plugin-tab-dot-0'));
      double compactScale() => tester
          .widget<Transform>(
            find.ancestor(of: dot, matching: find.byType(Transform)).first,
          )
          .transform
          .entry(0, 0);
      final samples = <double>[];
      for (var i = 0; i < 41; i++) {
        await tester.pump(const Duration(milliseconds: 10));
        samples.add(dot.evaluate().isEmpty ? 1 : compactScale());
      }
      expect(
        samples.take(19).any((scale) => scale < .99),
        isTrue,
        reason: 'Recoil should begin before the 200ms collapse ends.',
      );
      final pulses = [
        for (var i = 1; i < samples.length; i++)
          if (samples[i - 1] <= 1.01 && samples[i] > 1.01) samples[i],
      ];
      expect(pulses, hasLength(2));
      await tester.pumpAndSettle();
      expect(toggle, findsOneWidget);
      expect(tester.getCenter(toggle).dx, greaterThan(310));
      expect(installedLabel, findsNothing);
      expect(dotColor(0), theme.primary);
      expect(dotColor(1), Colors.grey.shade500);
      final position = scrollPosition();
      final offset = position.pixels;
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(position.pixels, offset);
      expect(installedLabel.hitTestable(), findsOneWidget);

      await swipeUp();
      await returnToTop(position);
      expect(installedLabel.hitTestable(), findsOneWidget);

      await tester.tap(marketLabel);
      await tester.pumpAndSettle();
      expectLegibleTabs(marketLabel, installedLabel);
      final search = find.byKey(const ValueKey('plugin-market-search'));
      final compactSearch = find.byTooltip('展开插件搜索');
      expect(
        find.ancestor(of: search, matching: find.byType(TideGlassIsland)),
        findsOneWidget,
      );
      await swipeUp();
      expect(toggle, findsOneWidget);
      expect(marketLabel, findsNothing);
      expect(dotColor(0), Colors.grey.shade500);
      expect(dotColor(1), theme.primary);
      expect(search, findsNothing);
      expect(compactSearch, findsOneWidget);
      expect(tester.getCenter(compactSearch).dx, greaterThan(310));
      final marketPosition = scrollPosition();
      final marketOffset = marketPosition.pixels;
      await tester.tap(compactSearch);
      await tester.pumpAndSettle();
      expect(search.hitTestable(), findsOneWidget);
      expect(marketPosition.pixels, marketOffset);
      await swipeUp();
      expect(compactSearch, findsOneWidget);
      final downStart = marketPosition.pixels;
      await tester.drag(list, const Offset(0, 55));
      await tester.pumpAndSettle();
      expect(marketPosition.pixels, inExclusiveRange(0, downStart));
      expect(search.hitTestable(), findsOneWidget);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(marketLabel.hitTestable(), findsOneWidget);
      await swipeUp();
      expect(toggle, findsOneWidget);
      expect(dotColor(1), theme.primary);
      await returnToTop(scrollPosition());
      expect(marketLabel.hitTestable(), findsOneWidget);
      expect(search.hitTestable(), findsOneWidget);

      final pagination = find.byKey(const ValueKey('plugin-market-pagination'));
      final results = find.byKey(const ValueKey('plugin-market-results'));
      int? sliverChildCount() =>
          (tester.widget<ListView>(results).childrenDelegate
                  as SliverChildBuilderDelegate)
              .estimatedChildCount;
      Future<void> searchFor(String query) async {
        await tester.enterText(search, query);
        await tester.pumpAndSettle();
      }

      expect(pagination, findsNothing);
      await searchFor('  MARKET ENTRY  ');
      expect(pagination, findsOneWidget);
      expect(find.byTooltip('第 1 页'), findsOneWidget);
      expect(find.byTooltip('第 2 页'), findsOneWidget);
      expect(find.byTooltip('第 3 页'), findsOneWidget);
      expect(find.byTooltip('第 4 页'), findsNothing);
      expect(sliverChildCount(), 19); // 10 cards and 9 separators.
      expect(find.text('Market entry 0').hitTestable(), findsOneWidget);

      await tester.drag(results, const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(compactSearch, findsOneWidget);
      await tester.tap(find.byTooltip('第 2 页'));
      await tester.pumpAndSettle();
      final resultsScroll = find
          .descendant(of: results, matching: find.byType(Scrollable))
          .first;
      expect(tester.state<ScrollableState>(resultsScroll).position.pixels, 0);
      expect(find.text('Market entry 10').hitTestable(), findsOneWidget);
      expect(find.text('Market entry 0'), findsNothing);
      expect(sliverChildCount(), 19);

      await tester.tap(find.byTooltip('第 3 页'));
      await tester.pumpAndSettle();
      expect(find.text('Market entry 20').hitTestable(), findsOneWidget);
      expect(sliverChildCount(), 5);

      await searchFor('exact batch');
      expect(find.text('Market entry 0').hitTestable(), findsOneWidget);
      expect(sliverChildCount(), 19);
      expect(pagination, findsNothing);

      await searchFor('Market entry 22');
      expect(
        find
            .descendant(of: results, matching: find.text('Market entry 22'))
            .hitTestable(),
        findsOneWidget,
      );
      expect(sliverChildCount(), 1);
      expect(pagination, findsNothing);

      await searchFor('no matching plugin');
      expect(find.text('没有找到匹配的插件'), findsOneWidget);
      expect(pagination, findsNothing);

      await tester.tap(find.byTooltip('清空搜索'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(pagination, findsNothing);
      expect(sliverChildCount(), greaterThan(19));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('wallpaper shows through the plugin tabs and both bodies', (
    tester,
  ) async {
    final sqlite = SqliteBridge();
    SharedPreferences.setMockInitialValues({});
    const frame = ValueKey('plugin-wallpaper-frame');
    final directory = Directory.systemTemp.createTempSync('skytide-wallpaper');
    addTearDown(() => directory.deleteSync(recursive: true));
    final image = File('${directory.path}/red.png')
      ..writeAsBytesSync(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
        ),
      );
    final theme = TideTheme()
      ..configureBackgroundPreview(
        TideTheme(),
        path: image.path,
        opacity: .24,
        enableLiquidGlass: false,
      );
    addTearDown(theme.dispose);

    await tester.runAsync(() async {
      await sqlite.open();
      addTearDown(sqlite.close);
      final market = PluginMarket.instance;
      final previousPlugins = market.plugins;
      final previousIndex = market.hasIndex;
      final previousError = market.error;
      market.hasIndex = false;
      addTearDown(() {
        market.plugins = previousPlugins;
        market.hasIndex = previousIndex;
        market.error = previousError;
      });
      await DBManager().setKV(
        'plugin_market_index',
        jsonEncode({
          'plugins': [
            {
              'id': 'skytide-wallpaper-test-plugin',
              'name': 'Wallpaper test plugin',
              'author': 'Fixture',
              'description': 'Fixture',
              'repository': 'https://github.com/example/plugin',
              'version': '1.0.0',
              'commit': 'a' * 40,
            },
          ],
        }),
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: frame,
          child: SkyTideThemeProvider(
            theme: theme,
            child: const MaterialApp(home: PluginManagerPage()),
          ),
        ),
      );
      await PluginMarket.instance.refresh();
    });
    await tester.runAsync(() async {
      final wallpaper = find.byType(Image).first;
      final provider = tester.widget<Image>(wallpaper).image;
      await precacheImage(provider, tester.element(wallpaper));
    });
    final installed = find.byKey(const ValueKey(BuiltinPlatformEditor.id));
    for (var i = 0; i < 100 && installed.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
    }
    expect(installed, findsOneWidget);
    await tester.pump();

    Future<void> expectWallpaper() async {
      final capture = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(frame),
      );
      final pixels = await tester.runAsync(() async {
        final image = await capture.toImage();
        try {
          final rgba = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          return [
            // A gutter alongside the tabs and another alongside the list.
            for (final y in [80, 260])
              rgba.getUint32((y * image.width + 4) * 4),
          ];
        } finally {
          image.dispose();
        }
      });
      for (final pixel in pixels!) {
        expect(pixel >> 24, greaterThan(100));
        expect(pixel & 0x00FFFFFF, 0x000000FF);
      }
    }

    final marketEntry = find.text('Wallpaper test plugin');
    final marketCard = find.ancestor(
      of: marketEntry,
      matching: find.byType(TideDecoratedCard),
    );
    Color cardFill(Finder finder) =>
        (tester
                    .widget<Container>(
                      find
                          .descendant(
                            of: finder,
                            matching: find.byType(Container),
                          )
                          .first,
                    )
                    .decoration!
                as BoxDecoration)
            .color!;
    Color installedFill() => cardFill(installed);
    Color marketFill() => cardFill(marketCard);

    await expectWallpaper();
    expect(installedFill().a, closeTo(.72, .01));
    await tester.tap(find.text('插件市场'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await expectWallpaper();
    expect(marketFill().a, closeTo(.72, .01));

    final dispatcher = tester.binding.platformDispatcher;
    addTearDown(dispatcher.clearPlatformBrightnessTestValue);
    for (final dark in [false, true]) {
      dispatcher.platformBrightnessTestValue = dark
          ? Brightness.dark
          : Brightness.light;
      for (final hasWallpaper in [true, false]) {
        theme.configureBackgroundPreview(
          theme,
          path: hasWallpaper ? image.path : '',
          opacity: .24,
          enableLiquidGlass: false,
        );
        await tester.pumpAndSettle();
        final expected = hasWallpaper ? (dark ? .66 : .72) : 1.0;
        expect(marketFill().a, closeTo(expected, .01));
        if (!hasWallpaper) expect(marketFill(), theme.surface);
        await tester.tap(find.text('插件列表'));
        await tester.pumpAndSettle();
        expect(installedFill().a, closeTo(expected, .01));
        if (!hasWallpaper) expect(installedFill(), theme.surface);
        await tester.tap(find.text('插件市场'));
        await tester.pumpAndSettle();
      }
    }
    theme.configureBackgroundPreview(
      theme,
      path: image.path,
      opacity: .24,
      enableLiquidGlass: true,
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: marketCard, matching: find.byType(TideLiveGlass)),
      findsOneWidget,
    );
    await tester.tap(find.text('插件列表'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: installed, matching: find.byType(TideLiveGlass)),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'exception button opens history and full details; deletion hides it',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final sqlite = SqliteBridge();
      final store = PluginFailureStore.instance;
      const id = 'test.failures';
      SharedPreferences.setMockInitialValues({});
      await tester.runAsync(() async {
        await sqlite.open();
        addTearDown(sqlite.close);
        await _installFixture(id, true);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(useMaterial3: true).withTideButtons(),
            home: const PluginManagerPage(),
          ),
        );
      });

      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 150 && finder.evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        expect(finder, findsAtLeastNWidgets(1));
        await tester.pumpAndSettle();
      }

      final card = find.byKey(const ValueKey(id));
      final logButton = find.byTooltip('插件异常日志');
      await waitFor(card);
      expect(logButton, findsNothing);
      await tester.runAsync(() async {
        await store.record(id, 'first error');
        store.log(id, 'last plugin operation');
        await store.record(id, 'complete error text');
      });
      await waitFor(logButton);
      final badge = find.descendant(
        of: logButton,
        matching: find.byIcon(Icons.report_gmailerrorred_rounded),
      );
      final pluginIcon = find
          .ancestor(
            of: find.descendant(
              of: card,
              matching: find.byIcon(Icons.power_rounded),
            ),
            matching: find.byType(ClipRRect),
          )
          .first;
      expect(tester.getSize(badge).width, 24);
      expect(
        tester.getTopLeft(badge).dy - tester.getBottomLeft(pluginIcon).dy,
        greaterThanOrEqualTo(4),
      );
      final author = find.text('Fixture · 版本:1.0.0', findRichText: true);
      expect(
        tester.getCenter(logButton).dx,
        lessThan(tester.getCenter(author).dx),
      );
      expect(
        tester.getCenter(logButton).dy,
        closeTo(tester.getCenter(author).dy, 1),
      );

      final title = find.text(id);
      final titleRect = tester.getRect(title);
      final badgeWidth = tester.getRect(badge).width;
      final finger = await tester.startGesture(tester.getCenter(logButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      expect(tester.getRect(badge).width, lessThan(badgeWidth));
      expect(tester.getRect(title), titleRect);
      await tester.runAsync(finger.up);
      final removeOne = find.byTooltip('删除此记录');
      await waitFor(removeOne);
      expect(removeOne, findsNWidgets(2));
      final dates = find.textContaining(
        RegExp(r'\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}'),
      );
      expect(dates, findsNWidgets(2));
      await tester.runAsync(() => tester.tap(dates.first));
      await tester.runAsync(() => tester.pump());
      await waitFor(find.text('complete error text'));
      expect(find.textContaining('last plugin operation'), findsOneWidget);
      final detail = find.ancestor(
        of: find.text('异常详情'),
        matching: find.byType(TideIslandScaffold),
      );
      expect(detail, findsOneWidget);
      await tester.tap(
        find.descendant(
          of: detail,
          matching: find.widgetWithIcon(
            TideGlassIsland,
            Icons.arrow_back_ios_new_rounded,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.runAsync(() => tester.tap(removeOne.first));
      for (var i = 0; i < 100 && removeOne.evaluate().length != 1; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      expect(removeOne, findsOneWidget);
      await tester.tap(find.text('全部删除'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(find.text('删除全部')));
      await waitFor(find.text('暂无异常记录'));
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(logButton, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('built-in card keeps standard spacing and stays last on reload', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(450, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final sqlite = SqliteBridge();
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() async {
      await sqlite.open();
      addTearDown(sqlite.close);
      await _installFixture('test.enabled', true);
      await _installFixture('test.disabled', false);
      await tester.pumpWidget(const MaterialApp(home: PluginManagerPage()));
      await PluginMarket.instance.refresh();
    });

    final builtIn = find.byKey(const ValueKey(BuiltinPlatformEditor.id));
    final enabled = find.byKey(const ValueKey('test.enabled'));
    final disabled = find.byKey(const ValueKey('test.disabled'));
    final added = find.byKey(const ValueKey('test.added'));
    final enableTools = find.byTooltip('启用机器人工具');
    final disableTools = find.byTooltip('停用机器人工具');

    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 150; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (finder.evaluate().isNotEmpty) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      expect(finder, findsOneWidget);
    }

    void after(Finder lower, Finder upper) {
      expect(
        tester.getTopLeft(lower).dy,
        greaterThan(tester.getTopLeft(upper).dy),
      );
    }

    await waitFor(builtIn);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(TideGlassIsland), findsNWidgets(2));
    expect(find.text('插件'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('导入插件 ZIP'), findsOneWidget);
    after(disabled, enabled);
    after(builtIn, disabled);
    expect(tester.getSize(builtIn), tester.getSize(enabled));
    expect(find.text('SkyTide · 版本:1.0.0', findRichText: true), findsOneWidget);
    for (final tooltip in ['从本地 ZIP 更新', '卸载插件', '选择启用的机器人']) {
      expect(
        find.descendant(of: builtIn, matching: find.byTooltip(tooltip)),
        findsNothing,
      );
    }
    await tester.runAsync(() => tester.tap(disableTools));
    await waitFor(enableTools);
    after(builtIn, disabled);

    await tester.runAsync(() async {
      await _installFixture('test.added', true);
      await tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh();
    });
    await waitFor(added);
    after(builtIn, added);
    await tester.runAsync(() => tester.tap(enableTools));
    await waitFor(disableTools);
    after(builtIn, added);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
