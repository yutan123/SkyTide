import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skytide/db.dart';
import 'package:skytide/sticker_manager_page.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_popover.dart';

import 'support/sqlite_bridge.dart';

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(finder, findsOneWidget);
}

void main() {
  testWidgets('sticker category and actions use anchored popovers', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final sqlite = SqliteBridge();
    addTearDown(sqlite.close);
    await tester.runAsync(() async {
      await sqlite.open();
      for (final (id, category, date) in [
        ('happy', '开心', 2),
        ('sleep', '睡觉', 1),
      ]) {
        await DBManager().insertSticker({
          'id': id,
          'emotion': category,
          'file_path': '',
          'created_at': date,
        });
      }
      await tester.pumpWidget(
        SkyTideThemeProvider(
          theme: TideTheme(),
          child: const MaterialApp(home: StickerManagerPage()),
        ),
      );
    });

    final categories = find.byTooltip('查看表情包分类');
    final actions = find.byTooltip('表情包操作');
    await _waitFor(tester, find.text('开心'));
    expect(find.byType(PopupMenuButton<String>), findsNothing);
    expect(
      tester.getCenter(categories.first).dx,
      lessThan(tester.getCenter(actions.first).dx),
    );
    await tester.tap(categories.at(1));
    await tester.pumpAndSettle();
    expect(find.text('分类：睡觉'), findsOneWidget);
    expect(find.text('分类：开心'), findsNothing);
    await tester.tapAt(const Offset(760, 540));
    await tester.pumpAndSettle();

    await tester.tap(actions.first);
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate((widget) => widget is TidePopoverItem),
      findsNWidgets(2),
    );
    expect(find.text('复制表情包编号'), findsNothing);
    await tester.runAsync(() async => tester.tap(find.text('停用')));
    await _waitFor(tester, find.text('开心（停用）'));
    await tester.pumpAndSettle();

    await tester.tap(actions.first);
    await tester.pumpAndSettle();
    expect(find.text('启用'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.text('删除表情包？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('开心（停用）'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
