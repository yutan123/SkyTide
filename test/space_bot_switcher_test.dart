import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/builtin_generation_settings.dart';
import 'package:skytide/db.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_glass_island.dart';
import 'package:skytide/tide_popover.dart';
import 'package:skytide/ui_space_square.dart';

import 'support/sqlite_bridge.dart';

void main() {
  testWidgets('space uses the fast popover for 2–4 bots and a sheet for 5', (
    tester,
  ) async {
    final sqlite = SqliteBridge();
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    tester.view.padding = const FakeViewPadding(top: 30);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> addBots(int first, int last) async {
      for (var i = first; i <= last; i++) {
        await DBManager().insertBot({
          'id': 'bot-$i',
          'name': switch (i) {
            1 => '甲',
            2 => '乙',
            _ => '伙伴 $i',
          },
        });
      }
    }

    Future<void> until(bool Function() condition) async {
      await tester.runAsync(() async {
        for (var i = 0; i < 100 && !condition(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 15));
          await tester.pump(const Duration(milliseconds: 16));
        }
      });
      expect(condition(), isTrue);
    }

    await tester.runAsync(() async {
      await sqlite.open();
      addTearDown(sqlite.close);
      // Avoid running unrelated AI/media lease timers in this UI test.
      await DBManager().setKV(BuiltinGenerationSettings.dailyQuote, 'false');
      await addBots(1, 1);
      await DBManager().updateBot('bot-1', {'daily_quote': '旧字段。'});
      await DBManager().setKV('quote_text_bot-1', '甲今天的一言。');
      await DBManager().setKV('quote_text_bot-2', '乙今天的一言。');
      await tester.pumpWidget(
        SkyTideThemeProvider(
          theme: TideTheme(),
          child: MaterialApp(
            home: Scaffold(
              body: ValueListenableBuilder(
                valueListenable: active,
                builder: (context, visible, _) => SpacePage(isActive: visible),
              ),
            ),
          ),
        ),
      );
    });
    final trigger = find.byTooltip('切换机器人');
    final popover = find.byWidgetPredicate(
      (widget) =>
          widget is CustomSingleChildLayout &&
          widget.delegate is TidePopoverLayout,
    );
    Future<void> reenter() async {
      active.value = false;
      await tester.pump();
      active.value = true;
      await tester.runAsync(tester.pump);
    }

    await until(() => find.text('甲今天的一言。').evaluate().isNotEmpty);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(TideGlassIsland), findsNothing);
    final systemBars = find.ancestor(
      of: find.text('甲'),
      matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
    );
    final style = tester
        .widget<AnnotatedRegion<SystemUiOverlayStyle>>(systemBars)
        .value;
    expect(style.statusBarColor, Colors.transparent);
    expect(style.systemStatusBarContrastEnforced, isFalse);
    final scroll = find.ancestor(
      of: find.text('甲'),
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scroll).position;
    expect(tester.getTopLeft(find.text('甲')).dy, greaterThan(30));
    expect(tester.getTopLeft(scroll).dy, 0);
    position.jumpTo(50);
    await tester.pump();
    expect(tester.getTopLeft(find.text('甲')).dy, lessThan(30));
    position.jumpTo(0);
    await tester.pump();
    expect(trigger, findsNothing);
    await tester.runAsync(() => addBots(2, 2));
    await reenter();
    await until(() => trigger.evaluate().isNotEmpty);
    expect(find.text('甲今天的一言。'), findsOneWidget);
    expect(find.text('旧字段。'), findsNothing);

    Future<void> open() async {
      await tester.tap(trigger);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
    }

    await open();
    expect(popover, findsOneWidget);
    expect(find.byType(ListTile), findsNWidgets(2));
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    final firstRow = find.byType(ListTile).first;
    expect(tester.getSize(firstRow).width, 104);
    expect(
      tester.getTopRight(firstRow).dx,
      closeTo(tester.getTopRight(trigger).dx, 1),
    );
    expect(
      ModalRoute.of(tester.element(popover))!.animation!.status,
      AnimationStatus.completed,
    );
    expect(
      tester.getTopLeft(find.byType(ListTile).first).dy,
      greaterThan(tester.getBottomLeft(trigger).dy),
    );
    final second = find.widgetWithText(ListTile, '乙');
    await tester.runAsync(() async {
      await tester.tap(second);
      await tester.pump();
    });
    await until(
      () => find
          .descendant(of: trigger, matching: find.text('乙'))
          .evaluate()
          .isNotEmpty,
    );
    await until(() => find.text('乙今天的一言。').evaluate().isNotEmpty);
    expect(find.text('甲今天的一言。'), findsNothing);
    expect(
      await tester.runAsync(() => DBManager().getKV('space_selected_bot_id')),
      'bot-2',
    );
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await addBots(3, 4);
      await DBManager().updateBot('bot-2', {
        'name': '伙伴二',
        'daily_quote': '乙的旧字段。',
      });
      await DBManager().updateBot('bot-3', {'name': 'ABCDEabcde'});
    });
    await reenter();
    await until(() => find.text('伙伴二').evaluate().isNotEmpty);
    expect(find.text('乙今天的一言。'), findsOneWidget);
    expect(find.text('乙的旧字段。'), findsNothing);
    await open();
    expect(popover, findsOneWidget);
    expect(find.byType(ListTile), findsNWidgets(4));
    expect(tester.getSize(firstRow).width, inExclusiveRange(104, 248));
    Navigator.of(tester.element(popover)).pop();
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await DBManager().updateBot('bot-3', {'name': '天空' * 30});
      await DBManager().updateBot('bot-2', {'name': '伙伴四'});
    });
    await reenter();
    await until(() => find.text('伙伴四').evaluate().isNotEmpty);
    await open();
    expect(tester.getSize(firstRow).width, 248);
    final longName = find.text('天空' * 30);
    expect(tester.widget<Text>(longName).overflow, TextOverflow.ellipsis);
    Navigator.of(tester.element(popover)).pop();
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await addBots(5, 5);
      await DBManager().updateBot('bot-2', {'name': '伙伴二号'});
    });
    await reenter();
    await until(() => find.text('伙伴二号').evaluate().isNotEmpty);
    await open();
    await tester.pumpAndSettle();
    expect(popover, findsNothing);
    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.byType(ListTile)),
      findsNWidgets(5),
    );
    final dividers = tester
        .widgetList<Divider>(
          find.descendant(of: sheet, matching: find.byType(Divider)),
        )
        .toList();
    expect(dividers, hasLength(4));
    expect(
      dividers.map((line) => line.color),
      everyElement(Colors.grey.shade300),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    // The Android vital snapshot races a 30s renewal delay against completion.
    await tester.pump(const Duration(seconds: 31));
  });
}
