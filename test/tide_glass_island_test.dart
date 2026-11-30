import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/bot_data_page.dart';
import 'package:skytide/db.dart';
import 'package:skytide/future_tasks_page.dart';
import 'package:skytide/interface_theme_page.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_glass_island.dart';
import 'package:skytide/tide_liquid_glass.dart';
import 'package:skytide/ui_create_bot.dart';
import 'package:skytide/world_book_detail_page.dart';

import 'support/sqlite_bridge.dart';

class _TestTheme extends TideTheme {
  _TestTheme({this.background = false, this.messaging = false});

  final bool background;
  final bool messaging;

  @override
  bool get hasGlobalBackground => background;
  @override
  bool get enableLiquidGlass => true;
  @override
  bool get usesMessagingLayout => messaging;
}

Widget _app(TideTheme theme, Widget page, {double top = 0}) {
  return SkyTideThemeProvider(
    theme: theme,
    child: MaterialApp(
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

  double titleOpacity(WidgetTester tester, String title) => tester
      .widget<Opacity>(
        find
            .ancestor(of: find.text(title), matching: find.byType(Opacity))
            .first,
      )
      .opacity;

  testWidgets('theme picker changes only its toolbar in SkyTide', (
    tester,
  ) async {
    await tester.pumpWidget(_app(TideTheme(), const InterfaceThemePage()));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    expect(islands, findsNWidgets(2));
    expect(find.text('界面风格'), findsOneWidget);
    await tester.tap(find.text('Telegram').first);
    await tester.pumpAndSettle();
    expect(find.byType(ListView), findsOneWidget);
    expect(islands, findsNWidgets(2));
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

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
    expect(find.text('TA的数据'), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    expect(islands, findsNWidgets(2));
    final original = tester.getRect(back);
    final scroll = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    scroll.jumpTo(105);
    await tester.pumpAndSettle();
    expect(titleOpacity(tester, 'TA的数据'), 0);
    expect(tester.getRect(back), original);
    scroll.jumpTo(0);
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
      if (detailScroll.position.maxScrollExtent > 62) {
        detailScroll.jumpTo(75);
        await tester.pumpAndSettle();
        expect(titleOpacity(tester, vitalTitles[i]), 0);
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
      expect(titleOpacity(tester, '未来任务'), 0);
      expect(tester.getRect(back), backRect);
      expect(tester.getRect(refresh), refreshRect);
      expect(refresh.hitTestable(), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(refresh);
        await tester.pump();
      });
      await _untilVisible(tester, find.text('还没有未来任务'));
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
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
    expect(find.byType(TideLiquidGlass), findsOneWidget);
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

  testWidgets('world book scrolls beneath shade and keeps only back active', (
    tester,
  ) async {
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
    expect(islands, findsNWidgets(3));
    final original = tester.getRect(back);
    expect(original.top, 34);
    final scroll = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    final actionsOpacity = find
        .ancestor(of: tasks, matching: find.byType(Opacity))
        .first;
    final shade = find.descendant(
      of: find.byType(TideGlassIslandHeader),
      matching: find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            (w.decoration as BoxDecoration).gradient != null,
      ),
    );
    expect(tester.widget<Opacity>(actionsOpacity).opacity, 1);
    expect(shade, findsNothing);

    scroll.jumpTo(24);
    await tester.pump();
    expect(
      tester.widget<Opacity>(actionsOpacity).opacity,
      inExclusiveRange(0, 1),
    );
    expect(shade, findsOneWidget);
    expect(tester.getRect(back), original);

    scroll.jumpTo(100);
    await tester.pumpAndSettle();
    expect(tester.widget<Opacity>(actionsOpacity).opacity, 0);
    expect(tasks.hitTestable(), findsNothing);
    expect(tester.getRect(back), original);
    expect(shade, findsOneWidget);

    scroll.jumpTo(0);
    await tester.pumpAndSettle();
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
  });
}
