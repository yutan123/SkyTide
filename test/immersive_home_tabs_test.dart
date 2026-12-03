import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skytide/db.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_glass_island.dart';
import 'package:skytide/ui_chat_list.dart';
import 'package:skytide/ui_profile.dart';
import 'package:skytide/ui_space_square.dart';

import 'support/sqlite_bridge.dart';

void main() {
  const top = 32.0;

  void setStatusBar(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: top);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
  }

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(finder, findsOneWidget);
  }

  void expectImmersive(WidgetTester tester, Finder scroll) {
    final region = find.ancestor(
      of: scroll,
      matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
    );
    final style = tester
        .widget<AnnotatedRegion<SystemUiOverlayStyle>>(region)
        .value;
    expect(style.statusBarColor, Colors.transparent);
    expect(style.systemStatusBarContrastEnforced, isFalse);
    expect(find.byType(AppBar), findsNothing);
    expect(tester.getTopLeft(scroll).dy, 0);
  }

  testWidgets(
    'SkyTide bot cards scroll behind the status bar without islands',
    (tester) async {
      setStatusBar(tester);
      final sqlite = SqliteBridge();
      final page = GlobalKey<ChatListPageState>();
      await tester.runAsync(() async {
        await sqlite.open();
        addTearDown(sqlite.close);
        for (var i = 0; i < 12; i++) {
          await DBManager().insertBot({
            'id': 'immersive-bot-$i',
            'name': '机器人 $i',
            'created_at': 1000 - i,
          });
        }
        await tester.pumpWidget(
          SkyTideThemeProvider(
            theme: TideTheme(),
            child: MaterialApp(home: ChatListPage(key: page)),
          ),
        );
        await page.currentState!.load();
      });
      await waitFor(tester, find.text('机器人 0'));
      final scroll = find.byType(Scrollable);
      final title = find.text('SkyTide');
      expectImmersive(tester, scroll);
      expect(find.byType(TideGlassIsland), findsNothing);
      final firstY = tester.getTopLeft(title).dy;
      expect(firstY, greaterThan(top));
      tester.state<ScrollableState>(scroll).position.jumpTo(48);
      await tester.pump();
      expect(tester.getTopLeft(title).dy, closeTo(firstY - 48, 1));
    },
  );

  testWidgets('profile scrolls behind the status bar without islands', (
    tester,
  ) async {
    setStatusBar(tester);
    tester.view.physicalSize = const Size(390, 640);
    addTearDown(tester.view.resetPhysicalSize);
    final sqlite = SqliteBridge();
    await tester.runAsync(() async {
      await sqlite.open();
      addTearDown(sqlite.close);
      await DBManager().insertKV('user_name', '小天');
      await tester.pumpWidget(
        SkyTideThemeProvider(
          theme: TideTheme(),
          child: const MaterialApp(home: Scaffold(body: ProfilePage())),
        ),
      );
    });

    final avatar = find.byType(CircleAvatar);
    await waitFor(tester, find.text('小天'));
    final scroll = find.byType(Scrollable);
    expectImmersive(tester, scroll);
    expect(find.byType(TideGlassIsland), findsNothing);
    final firstY = tester.getTopLeft(avatar).dy;
    expect(firstY, greaterThanOrEqualTo(top));
    final position = tester.state<ScrollableState>(scroll).position;
    expect(position.maxScrollExtent, greaterThan(firstY));
    position.jumpTo(firstY);
    await tester.pump();
    expect(tester.getTopLeft(avatar).dy, closeTo(0, 1));
  });

  testWidgets('feed scrolls behind the pinned games island', (tester) async {
    setStatusBar(tester);
    final sqlite = SqliteBridge();
    await tester.runAsync(() async {
      await sqlite.open();
      addTearDown(sqlite.close);
      for (var i = 0; i < 10; i++) {
        await DBManager().insertPost({
          'id': 'immersive-feed-$i',
          'author_id': 'me',
          'content': '测试动态 $i',
          'timestamp': 1000 - i,
        });
      }
      await tester.pumpWidget(
        SkyTideThemeProvider(
          theme: TideTheme(),
          child: const MaterialApp(home: Scaffold(body: SquarePage())),
        ),
      );
    });

    final post = find.text('测试动态 0');
    await waitFor(tester, post);
    final scroll = find.byType(Scrollable);
    final island = find.byType(TideGlassIsland);
    expectImmersive(tester, scroll);
    expect(tester.widget<TideGlassIsland>(island).circular, isTrue);
    final islandRect = tester.getRect(island);
    expect(islandRect.top, greaterThan(top));
    expect(tester.getTopLeft(post).dy, greaterThan(islandRect.bottom));
    tester.state<ScrollableState>(scroll).position.jumpTo(90);
    await tester.pump();
    expect(tester.getTopLeft(post).dy, lessThan(islandRect.bottom));
    expect(tester.getRect(island), islandRect);

    await tester.tap(find.byTooltip('打开小游戏'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('games')), findsOneWidget);
    expect(find.byTooltip('返回动态'), findsOneWidget);
    expect(tester.getRect(island), islandRect);
    await tester.tap(find.byTooltip('返回动态'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('feeds')), findsOneWidget);
  });
}
