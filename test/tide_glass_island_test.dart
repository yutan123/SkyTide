import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/advanced_settings_page.dart';
import 'package:skytide/bot_data_page.dart';
import 'package:skytide/bot_reference_images_page.dart';
import 'package:skytide/db.dart';
import 'package:skytide/future_tasks_page.dart';
import 'package:skytide/interface_theme_page.dart';
import 'package:skytide/legal_pages.dart';
import 'package:skytide/permission_management_page.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_glass_island.dart';
import 'package:skytide/tide_liquid_glass.dart';
import 'package:skytide/tide_live_glass.dart';
import 'package:skytide/tide_popover.dart';
import 'package:skytide/tide_settings_group.dart';
import 'package:skytide/ui_create_bot.dart';
import 'package:skytide/ui_profile.dart';
import 'package:skytide/ui_space_square.dart';
import 'package:skytide/wallpaper_readability.dart';
import 'package:skytide/world_book_detail_page.dart';

import 'support/sqlite_bridge.dart';

class _TestTheme extends TideTheme {
  _TestTheme({this.background = false, this.messaging = false, this.palette});

  final bool background;
  final bool messaging;
  final WallpaperPalette? palette;

  @override
  WallpaperPalette? get wallpaperPalette => palette ?? super.wallpaperPalette;
  @override
  bool get hasGlobalBackground => background;
  @override
  bool get enableLiquidGlass => true;
  @override
  bool get usesMessagingLayout => messaging;
}

class _ReferenceWallpaperTheme extends _TestTheme {
  _ReferenceWallpaperTheme(this.file, {super.palette})
    : super(background: true);

  final File file;

  @override
  String get globalBackground => file.path;

  @override
  bool get isGlobalBackgroundReady => true;

  @override
  ImageProvider<Object> get globalBackgroundImage => FileImage(file);
}

Widget _app(TideTheme theme, Widget page, {double top = 0}) {
  return SkyTideThemeProvider(
    theme: theme,
    child: MaterialApp(
      theme: ThemeData(pageTransitionsTheme: tidePageTransitionsTheme),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(padding: EdgeInsets.only(top: top)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => page)),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
}

Future<void> _untilVisible(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 100; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
  }
  expect(finder, findsOneWidget);
}

void main() {
  final back = find.byTooltip('Back');
  final islands = find.byType(TideGlassIsland);

  for (final (title, page) in <(String, Widget)>[
    ('普通设置', const GeneralSettingsPage()),
    ('高级设置', const AdvancedSettingsPage()),
    (
      '通知管理',
      const NotificationSettingsPage(
        initialUnread: true,
        initialKeepRunning: false,
      ),
    ),
    ('权限管理', const PermissionManagementPage()),
  ]) {
    testWidgets('$title uses a scroll-linked floating header', (tester) async {
      await tester.binding.setSurfaceSize(
        Size(360, switch (page) {
          NotificationSettingsPage() => 240,
          GeneralSettingsPage() => 520,
          _ => 320,
        }),
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final sqlite = SqliteBridge();
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(_app(TideTheme(), page, top: 24));
      await tester.runAsync(() async {
        await sqlite.open();
        addTearDown(sqlite.close);
        if (page is GeneralSettingsPage) {
          await DBManager().insertKV('show_message_time', 'false');
        } else if (page is AdvancedSettingsPage) {
          await DBManager().insertKV('image_compression_enabled', 'false');
        }
        await tester.tap(find.text('open'));
        await tester.pump();
      });
      await tester.pumpAndSettle();
      final loadedSwitch = switch (page) {
        GeneralSettingsPage() => '显示消息发送时间',
        AdvancedSettingsPage() => '自动压缩画质',
        _ => null,
      };
      if (loadedSwitch != null) {
        final tile = find.ancestor(
          of: find.text(loadedSwitch),
          matching: find.byWidgetPredicate(
            (widget) => widget is SwitchListTile && !widget.value,
          ),
        );
        await _untilVisible(tester, tile);
      }

      if (page is GeneralSettingsPage || page is AdvancedSettingsPage) {
        final general = page is GeneralSettingsPage;
        final group = find.byType(TideSettingsGroup).first;
        Finder inside(Finder matching) =>
            find.descendant(of: group, matching: matching);
        final first = inside(find.text(general ? '今日一言生成' : '自动压缩画质'));
        final second = inside(find.text(general ? '世界书记录' : '音频自动压缩'));
        final descriptions = inside(find.byType(TideSettingsDescription));
        final lines = inside(find.byType(TideSettingsDivider));
        expect(descriptions, findsNWidgets(3));
        expect(lines, findsNWidgets(2));
        expect(
          tester.getBottomLeft(first).dy,
          lessThanOrEqualTo(tester.getTopLeft(descriptions.first).dy),
        );
        expect(
          tester.getBottomLeft(descriptions.first).dy,
          lessThan(tester.getTopLeft(lines.first).dy),
        );
        expect(
          tester.getBottomLeft(lines.first).dy,
          lessThan(tester.getTopLeft(second).dy),
        );
        expect(find.byTooltip('说明'), findsNothing);
        final list = tester.widget<ListView>(find.byType(ListView).first);
        final sections = (list.childrenDelegate as SliverChildListDelegate)
            .children
            .whereType<TideSettingsSectionHeader>()
            .map((header) => header.title);
        if (general) {
          expect(
            sections,
            containsAll([
              '消息显示',
              '对话感知',
              '回复节奏',
              '主动联系',
              '联网搜索',
              '图像生成',
              '语音与通话',
              '表情包',
              '智能辅助',
              '生活与动态',
            ]),
          );
        } else {
          expect(
            sections,
            containsAll(['媒体压缩', '交互反馈', '设备感知与主动联系', '局域网服务', '调试']),
          );
        }
        final switchTheme = Theme.of(tester.element(first)).switchTheme;
        expect(switchTheme.trackOutlineColor?.resolve({}), Colors.transparent);
        expect(
          switchTheme.thumbColor?.resolve({WidgetState.selected}),
          Colors.white,
        );
        for (final description in tester.widgetList<TideSettingsDescription>(
          descriptions,
        )) {
          expect(description.text.length, lessThanOrEqualTo(45));
        }
      }

      final heading = find.text(title);
      final list = find.byType(ListView).first;
      final scroll = find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first;
      final position = tester.state<ScrollableState>(scroll).position;
      final refresh = find.byTooltip('刷新权限状态');
      if (page is PermissionManagementPage) {
        expect(refresh, findsOneWidget);
        expect(find.text('权限由你掌控'), findsNothing);
        expect(find.text('建议开启的权限'), findsOneWidget);
      }
      final initialBack = tester.getRect(back);
      final initialRefresh = refresh.evaluate().isEmpty
          ? null
          : tester.getRect(refresh);
      final initialHeading = tester.getTopLeft(heading);
      expect(find.byType(AppBar), findsNothing);
      expect(
        tester
            .widget<Scaffold>(
              find.ancestor(of: heading, matching: find.byType(Scaffold)).first,
            )
            .appBar,
        isNull,
      );
      expect(tester.getTopLeft(list).dy, 0);
      expect(initialBack.top, 34);

      position.jumpTo(24);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(heading), initialHeading.translate(0, -24));
      expect(tester.getRect(back), initialBack);
      if (initialRefresh != null) {
        expect(tester.getRect(refresh), initialRefresh);
        expect(refresh.hitTestable(), findsOneWidget);
      }
      if (page is AdvancedSettingsPage) {
        position.jumpTo(120);
        await tester.pumpAndSettle();
        expect(tester.getBottomLeft(heading).dy, lessThan(0));
        expect(tester.getRect(back), initialBack);
      }
      position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(heading), initialHeading);
      expect(tester.takeException(), isNull);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
    });
  }

  testWidgets(
    'standard page header preserves trailing actions on narrow screens',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var actions = 0;
      await tester.pumpWidget(
        _app(
          _TestTheme(background: true),
          Builder(
            builder: (context) => Scaffold(
              appBar: tidePageHeader(
                context,
                title: '这是一个很长的动态详情测试标题',
                islandAction: TideGlassIsland(
                  onPressed: () => actions++,
                  child: const Text('发布'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(islands, findsNWidgets(3));
      expect(find.byType(TideLiquidGlass), findsNWidgets(3));
      await tester.tap(find.text('发布'));
      expect(actions, 1);
      expect(tester.takeException(), isNull);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
    },
  );

  testWidgets(
    'required agreement shows its title island without a back button',
    (tester) async {
      await tester.pumpWidget(
        _app(_TestTheme(), const LegalAgreementPage(requiredAcceptance: true)),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(islands, findsOneWidget);
      expect(back, findsNothing);
    },
  );

  testWidgets('wallpaper glass is applied to both Space and TA data cards', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(_TestTheme(background: true), const SpacePage(previewOnly: true)),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    expect(
      find.descendant(
        of: find.byType(VitalMetricCard),
        matching: find.byType(TideLiquidGlass),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      _app(
        _TestTheme(background: true),
        const Scaffold(
          body: Center(
            child: SizedBox.square(
              dimension: 200,
              child: VitalMetricCard(data: {}, index: 0),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 550));
    expect(find.byType(VitalMetricCard), findsOneWidget);
    expect(find.byType(TideLiquidGlass), findsOneWidget);
  });

  testWidgets('bot creation hints increase contrast with a wallpaper', (
    tester,
  ) async {
    Future<Color?> hintColor(bool wallpaper) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        _app(_TestTheme(background: wallpaper), const CreateBotPage()),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 550));
      return tester
          .widget<TextField>(find.byType(TextField).first)
          .decoration
          ?.hintStyle
          ?.color;
    }

    final noWallpaper = await hintColor(false);
    final wallpaper = await hintColor(true);
    expect(
      wallpaper!.computeLuminance(),
      lessThan(noWallpaper!.computeLuminance()),
    );
  });

  testWidgets('short header titles have the same capsule minimum', (
    tester,
  ) async {
    Future<Size> size(String title) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: TideGlassIslandHeader(title: title, onBack: () {}),
          ),
        ),
      );
      return tester.getSize(islands.last);
    }

    expect(await size('插件'), const Size(92, 48));
    expect(await size('主题'), const Size(92, 48));
    expect((await size('添加未来任务')).width, greaterThan(92));
    expect(tester.getSize(islands.first), const Size.square(48));
  });

  testWidgets(
    'theme picker has glass cards and a floating toolbar in SkyTide',
    (tester) async {
      await tester.pumpWidget(
        _app(_TestTheme(background: true), const InterfaceThemePage()),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsNothing);
      expect(islands, findsNWidgets(2));
      expect(find.text('界面风格'), findsOneWidget);
      expect(find.byType(TideLiquidGlass), findsNWidgets(4));
      expect(
        find.descendant(
          of: find.byType(ListView),
          matching: find.byType(TideLiquidGlass),
        ),
        findsNWidgets(2),
      );
      await tester.tap(find.text('Telegram').first);
      await tester.pumpAndSettle();
      expect(find.byType(ListView), findsOneWidget);
      expect(islands, findsNWidgets(2));
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
    },
  );

  testWidgets('data dashboard and all six details use the floating header', (
    tester,
  ) async {
    final sqlite = SqliteBridge();
    await tester.binding.setSurfaceSize(const Size(360, 510));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(() async {
      await sqlite.open();
      addTearDown(sqlite.close);
      await DBManager().insertBot({'id': 'data', 'name': '测试机器人'});
      await tester.pumpWidget(
        _app(
          TideTheme(),
          const BotDataPage(botId: 'data', botName: '测试机器人'),
          top: 24,
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
    });
    await _untilVisible(tester, find.byType(VitalMetricCard));
    await tester.pumpAndSettle();
    final firstCard = find.byType(VitalMetricCard).first;
    final title = find.text('测试机器人 的生活轨迹');
    final updated = find.textContaining('最近更新');
    final explanation = find.textContaining('平均心率、心情、压力和步数每小时更新');
    final info = find.widgetWithIcon(IconButton, Icons.error_outline_rounded);
    final schedule = find.text('日程日历');
    expect(
      tester.getCenter(schedule).dy,
      closeTo(tester.getCenter(updated).dy, 1),
    );
    expect(
      tester.getTopLeft(firstCard).dy - tester.getBottomLeft(schedule).dy,
      closeTo(22, 2),
    );
    expect(
      tester.getTopLeft(info).dx,
      greaterThanOrEqualTo(tester.getTopRight(title).dx),
    );
    expect(explanation, findsNothing);
    await tester.tap(info);
    await tester.pumpAndSettle();
    final popover = find.ancestor(
      of: explanation,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is CustomSingleChildLayout &&
            widget.delegate is TidePopoverLayout,
      ),
    );
    expect(popover, findsOneWidget);
    expect(
      tester.getTopLeft(explanation).dy,
      greaterThan(tester.getBottomLeft(info).dy),
    );
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(explanation, findsNothing);
    expect(find.text('TA的数据'), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    expect(islands, findsNWidgets(2));
    final original = tester.getRect(back);
    final scroll = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    scroll.jumpTo(105);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('TA的数据')).dy, lessThan(0));
    expect(tester.getRect(back), original);
    scroll.jumpTo(0);
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await tester.tap(schedule);
      await tester.pump();
    });
    await _untilVisible(
      tester,
      find.byKey(const ValueKey('schedule-hour-grid')),
    );
    await tester.pumpAndSettle();
    expect(find.text('重新生成日程'), findsOneWidget);
    await tester.tap(back);
    await tester.pumpAndSettle();

    for (var i = 0; i < vitalTitles.length; i++) {
      final card = find.byType(VitalMetricCard).at(i);
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(card);
        await tester.pump();
      });
      await _untilVisible(tester, find.byType(VitalDetailPage));
      await _untilVisible(tester, find.text('变化趋势'));
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsNothing);
      expect(islands, findsNWidgets(2));
      expect(find.text(vitalTitles[i]), findsOneWidget);
      expect(tester.getRect(back), original);
      final detailScroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      if (detailScroll.position.maxScrollExtent > 95) {
        detailScroll.jumpTo(95);
        await tester.pumpAndSettle();
        expect(tester.getBottomLeft(find.text(vitalTitles[i])).dy, lessThan(0));
        expect(tester.getRect(back), original);
      }
      await tester.tap(back);
      await tester.pumpAndSettle();
    }
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets(
    'future task back and refresh remain fixed above the scrolled list',
    (tester) async {
      final sqlite = SqliteBridge();
      await tester.binding.setSurfaceSize(const Size(360, 340));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.runAsync(() async {
        await sqlite.open();
        addTearDown(sqlite.close);
        await tester.pumpWidget(
          _app(
            TideTheme(),
            const FutureTasksPage(botId: 'future', botName: '测试机器人'),
            top: 24,
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pump();
      });
      final refresh = find.byTooltip('刷新');
      await _untilVisible(tester, find.byType(ListView));
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsNothing);
      expect(islands, findsNWidgets(3));
      final backRect = tester.getRect(back);
      final refreshRect = tester.getRect(refresh);
      final scroll = tester.widget<ListView>(find.byType(ListView)).controller!;
      expect(scroll.position.maxScrollExtent, greaterThan(62));
      scroll.jumpTo(95);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.text('未来任务')).dy, lessThan(0));
      expect(tester.getRect(back), backRect);
      expect(tester.getRect(refresh), refreshRect);
      expect(refresh.hitTestable(), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(refresh);
        await tester.pump();
      });
      await _untilVisible(tester, find.text('还没有未来任务'));
      await tester.runAsync(() async {
        await tester.tap(find.text('添加任务'));
        await tester.pump();
      });
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsNothing);
      expect(find.text('添加未来任务'), findsOneWidget);
      expect(islands, findsNWidgets(2));
      await tester.runAsync(() async {
        await tester.tap(back);
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 30));
      });
      await tester.pumpAndSettle();
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
    },
  );

  testWidgets(
    'reference images page renders the global wallpaper behind the floating toolbar',
    (tester) async {
      final sqlite = SqliteBridge();
      final wallpaper = File('assets/images/logo.png').absolute;
      await tester.runAsync(() async {
        await sqlite.open();
        addTearDown(sqlite.close);
        await tester.pumpWidget(
          _app(
            _ReferenceWallpaperTheme(wallpaper),
            const BotReferenceImagesPage(),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pump();
      });
      await _untilVisible(tester, find.text('暂无机器人'));
      expect(find.text('生图参考图'), findsOneWidget);
      expect(islands, findsNWidgets(2));
      expect(
        find.descendant(
          of: find.byType(BotReferenceImagesPage),
          matching: find.byWidgetPredicate(
            (widget) => widget is Image && widget.image == FileImage(wallpaper),
          ),
        ),
        findsOneWidget,
      );
      final pageScaffold = find.descendant(
        of: find.byType(BotReferenceImagesPage),
        matching: find.byType(Scaffold),
      );
      expect(
        tester.widget<Scaffold>(pageScaffold).backgroundColor,
        Colors.transparent,
      );
    },
  );

  testWidgets('creation has two separate islands and returning still pops', (
    tester,
  ) async {
    await tester.pumpWidget(_app(TideTheme(), const CreateBotPage(), top: 28));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(islands, findsNWidgets(2));
    final buttonRect = tester.getRect(islands.first);
    final titleRect = tester.getRect(islands.last);
    expect(buttonRect.size, const Size.square(48));
    expect(buttonRect.top, 38);
    expect(titleRect.left, greaterThan(buttonRect.right));
    expect(find.text('创建机器人'), findsOneWidget);

    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('messaging-style bot editor still uses the old app bar', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(_TestTheme(messaging: true), const CreateBotPage(editBot: {})),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('编辑机器人'), findsOneWidget);
    expect(islands, findsNothing);
  });

  testWidgets('ordinary islands leave most of the backdrop visible', (
    tester,
  ) async {
    await tester.pumpWidget(
      SkyTideThemeProvider(
        theme: _TestTheme(),
        child: const MaterialApp(
          home: Scaffold(
            body: Center(child: TideGlassIsland(child: Text('Island'))),
          ),
        ),
      ),
    );
    final filter = find.descendant(
      of: islands,
      matching: find.byType(BackdropFilter),
    );
    final surface = tester.widget<Container>(
      find.descendant(of: filter, matching: find.byType(Container)),
    );
    expect((surface.decoration! as BoxDecoration).color!.a, lessThan(.4));
  });

  testWidgets('wallpaper selects the liquid renderer and a tap rebounds', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      SkyTideThemeProvider(
        theme: _TestTheme(background: true),
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: TideGlassIsland(
                circular: true,
                tooltip: 'Close',
                onPressed: () => taps++,
                child: const Icon(Icons.close),
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      tester.widget<TideLiquidGlass>(find.byType(TideLiquidGlass)).preset,
      TideGlassPreset.island,
    );
    final settings = tester
        .widget<TideLiveGlass>(find.byType(TideLiveGlass))
        .settings;
    expect(settings.glassColor.a, lessThan(.08));
    expect(settings.blur, lessThan(.5));
    final icon = find.byIcon(Icons.close);
    final original = tester.getRect(icon).width;
    final gesture = await tester.startGesture(tester.getCenter(icon));
    await tester.pump(const Duration(milliseconds: 110));
    await tester.pump(const Duration(milliseconds: 95));
    expect(tester.getRect(icon).width, lessThan(original));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 70));
    expect(tester.getRect(icon).width, greaterThan(original));
    await tester.pumpAndSettle();
    expect(tester.getRect(icon).width, closeTo(original, .001));
    expect(taps, 1);
  });

  testWidgets('scrolling a cached card keeps glass attached before settling', (
    tester,
  ) async {
    const cardKey = ValueKey('scrolling-glass-card');
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        _TestTheme(background: true),
        Scaffold(
          body: ListView(
            controller: controller,
            children: const [
              SizedBox(height: 260),
              RepaintBoundary(
                child: TideLiquidGlass.base(
                  key: cardKey,
                  child: SizedBox(height: 120),
                ),
              ),
              SizedBox(height: 900),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final card = find.byKey(cardKey);
    final live = find.byType(TideLiveGlass);
    final instance = tester.state(live);
    final restingRect = tester.getRect(card);
    final drag = await tester.startGesture(tester.getCenter(card));
    await drag.moveBy(const Offset(0, -40));
    await tester.pump(const Duration(milliseconds: 16));
    await drag.moveBy(const Offset(0, -45));
    await tester.pump(const Duration(milliseconds: 16));

    expect(controller.position.isScrollingNotifier.value, isTrue);
    expect(tester.getRect(card).top, lessThan(restingRect.top));
    expect(tester.getRect(card), tester.getRect(live));
    expect(tester.state(live), same(instance));

    // Let release velocity expire so the card stays on-screen after release.
    await tester.pump(const Duration(milliseconds: 100));
    await drag.up(timeStamp: const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(tester.state(live), same(instance));
    expect(tester.getRect(card), tester.getRect(live));
  });

  testWidgets(
    'predictive back keeps the same live glass layer on the moving card',
    (tester) async {
      const fieldKey = ValueKey('glass-field');
      await tester.pumpWidget(
        _app(
          _TestTheme(background: true),
          const Scaffold(
            body: Align(
              alignment: Alignment(.35, -.4),
              child: SizedBox(
                width: 240,
                child: TideLiquidGlass.base(child: TextField(key: fieldKey)),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final shader = find.byType(TideLiveGlass);
      final card = find.byType(TideLiquidGlass);
      final field = find.byKey(fieldKey);
      final fieldState = tester.element(field);
      final rest = tester.getRect(card);
      final shaderState = tester.state(shader);

      Future<Object?> gesture(String method, [Object? arguments]) async {
        const channel = SystemChannels.backGesture;
        Object? result;
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(method, arguments)),
          (reply) => result = channel.codec.decodeEnvelope(reply!),
        );
        return result;
      }

      Future<void> start() async {
        expect(
          await gesture('startBackGesture', {
            'touchOffset': [5.0, 300.0],
            'progress': 0.0,
            'swipeEdge': 0,
          }),
          isTrue,
        );
        await gesture('updateBackGestureProgress', {
          'touchOffset': [200.0, 300.0],
          'progress': .55,
          'swipeEdge': 0,
        });
      }

      await start();
      await tester.pump();
      expect(shader, findsOneWidget);
      expect(tester.state(shader), same(shaderState));
      expect(tester.getRect(card), isNot(rest));
      expect(tester.getRect(shader), tester.getRect(card));
      expect(tester.element(field), same(fieldState));

      await gesture('cancelBackGesture');
      await tester.pumpAndSettle();
      expect(tester.getRect(card), rest);
      expect(tester.state(shader), same(shaderState));
      expect(tester.element(field), same(fieldState));

      await start();
      await tester.pump();
      final dragged = tester.getRect(card);
      await gesture('commitBackGesture');
      await tester.pump();
      expect(tester.getRect(card), dragged);
      await tester.pumpAndSettle();
      expect(card, findsNothing);
      expect(find.text('open'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'world book and future task routes use one wallpaper ink palette',
    (tester) async {
      final sqlite = SqliteBridge();
      final theme = _ReferenceWallpaperTheme(
        File('assets/images/logo.png').absolute,
        palette: WallpaperPalette(
          samples: const [Colors.black],
          scrim: Colors.transparent,
          background: Colors.white,
          primary: const Color(0xff1c1c1e),
          secondary: const Color(0xff636366),
        ),
      );
      addTearDown(theme.dispose);
      await tester.runAsync(() async {
        await sqlite.open();
        addTearDown(sqlite.close);
        await DBManager().insertBot({'id': 'ink', 'name': '壁纸机器人'});
        await DBManager().insertMemory({
          'id': 'ink-memory',
          'bot_id': 'ink',
          'type': 'long_term',
          'category': '规则',
          'title': '规则测试条目',
          'content': '规则正文测试',
          'timestamp': 1,
        });
        await tester.pumpWidget(
          _app(
            theme,
            const WorldBookDetailPage(botId: 'ink', botName: '壁纸机器人'),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pump();
      });
      Color? color(String text) =>
          tester.widget<Text>(find.text(text)).style?.color;
      await _untilVisible(tester, find.text('规则测试条目'));
      await tester.pumpAndSettle();
      expect(theme.onBackgroundStrong, isNot(theme.textStrong));
      expect(color('壁纸机器人'), theme.onBackgroundStrong);
      expect(color('角色眼中的你'), theme.onBackgroundStrong);
      expect(color('规则测试条目'), theme.onBackgroundStrong);
      expect(color('规则正文测试'), theme.onBackgroundWeak);
      final scroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      scroll.jumpTo(36);
      await tester.pump();
      expect(color('规则正文测试'), theme.onBackgroundWeak);
      await tester.runAsync(() async {
        await tester.tap(find.text('未来任务'));
        await tester.pump();
      });
      await _untilVisible(tester, find.text('还没有未来任务'));
      await tester.pumpAndSettle();
      expect(color('壁纸机器人 的安排'), theme.onBackgroundStrong);
      expect(color('还没有未来任务'), theme.onBackgroundStrong);
      expect(color('也可以在聊天里让 TA 安排任务'), theme.onBackgroundWeak);
    },
  );

  testWidgets(
    'world book title slides under a soft shade; both actions stay pinned',
    (tester) async {
      final sqlite = SqliteBridge();
      await tester.binding.setSurfaceSize(const Size(360, 440));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.runAsync(() async {
        await sqlite.open();
        addTearDown(sqlite.close);
        await DBManager().insertBot({'id': 'test', 'name': '测试机器人'});
        for (var i = 0; i < 10; i++) {
          await DBManager().insertMemory({
            'id': 'memory-$i',
            'bot_id': 'test',
            'type': 'long_term',
            'content': '世界书测试条目 $i',
            'timestamp': i,
          });
        }
        await tester.pumpWidget(
          _app(
            TideTheme(),
            const WorldBookDetailPage(botId: 'test', botName: '测试机器人'),
            top: 24,
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pump();
      });

      final tasks = find.text('未来任务');
      await _untilVisible(tester, tasks);
      await tester.pumpAndSettle();
      final taskTheme = TideTheme.of(tester.element(tasks));
      expect(tester.widget<Text>(tasks).style!.color, taskTheme.textStrong);
      expect(
        tester.widget<Icon>(find.byIcon(Icons.schedule_rounded)).color,
        taskTheme.textStrong,
      );
      expect(islands, findsNWidgets(3));
      final original = tester.getRect(back);
      expect(original.top, 34);
      final scroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      final tasksStart = tester.getTopLeft(tasks);
      final title = find.text('世界书');
      final titleStart = tester.getTopLeft(title);
      final shade = find.descendant(
        of: find.byType(TideGlassIslandHeader),
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              (w.decoration as BoxDecoration).gradient != null,
        ),
      );
      expect(shade, findsOneWidget);
      final gradient =
          (tester.widget<DecoratedBox>(shade).decoration as BoxDecoration)
                  .gradient!
              as LinearGradient;
      final alphas = gradient.colors.map((color) => color.a).toList();
      expect(alphas.first, lessThanOrEqualTo(.20));
      expect(alphas.last, 0);
      expect(
        alphas,
        orderedEquals([...alphas]..sort((a, b) => b.compareTo(a))),
      );
      expect(alphas.length, greaterThan(3));

      scroll.jumpTo(24);
      await tester.pump();
      expect(tester.getTopLeft(tasks), tasksStart);
      expect(tester.getTopLeft(title), titleStart.translate(0, -24));
      expect(shade, findsOneWidget);
      expect(tester.getRect(back), original);

      scroll.jumpTo(100);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(title).dy, lessThan(0));
      expect(tester.getTopLeft(tasks), tasksStart);
      expect(tasks.hitTestable(), findsOneWidget);
      expect(tester.getRect(back), original);
      expect(shade, findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(tasks);
        await tester.pump();
      });
      await _untilVisible(tester, find.byType(FutureTasksPage));
      await tester.pump(const Duration(milliseconds: 400));
      Navigator.of(tester.element(find.byType(FutureTasksPage))).pop();
      await tester.pumpAndSettle();
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
