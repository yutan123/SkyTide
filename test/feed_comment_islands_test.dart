import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/db.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_glass_island.dart';
import 'package:skytide/ui_space_square.dart';

import 'support/sqlite_bridge.dart';

void main() {
  testWidgets('comment islands clear the keyboard and send a nested reply', (
    tester,
  ) async {
    final sqlite = SqliteBridge();
    const postId = 'floating-comments';
    var saved = false;
    await tester.runAsync(() async {
      await sqlite.open();
      addTearDown(sqlite.close);
      await DBManager().insertPost({'id': postId});
      await DBManager().insertPostComment({
        'id': 'parent',
        'post_id': postId,
        'author_id': '小天',
        'content': '第一条评论',
        'timestamp': 1,
      });
    });
    await tester.pumpWidget(
      SkyTideThemeProvider(
        theme: TideTheme(),
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => openFeedDetail(context, {
                  'id': postId,
                  'comments': 1,
                  'likes': 0,
                  'content': '测试动态',
                }, onUpdate: () => saved = true),
                child: const Text('打开动态'),
              ),
            ),
          ),
        ),
      ),
    );

    Future<void> until(bool Function() condition) async {
      await tester.runAsync(() async {
        for (var i = 0; i < 100 && !condition(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 15));
          await tester.pump(const Duration(milliseconds: 16));
        }
      });
      expect(condition(), isTrue);
    }

    final parent = find.text('第一条评论');
    await tester.runAsync(() async {
      await tester.tap(find.text('打开动态'));
      await tester.pump();
    });
    await until(() => parent.evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    final field = find.byType(TextField);
    final inputIsland = find.ancestor(
      of: field,
      matching: find.byType(TideGlassIsland),
    );
    final send = find.byTooltip('发送评论');
    final sendIsland = find.ancestor(
      of: send,
      matching: find.byType(TideGlassIsland),
    );
    expect(inputIsland, findsOneWidget);
    expect(tester.widget<TideGlassIsland>(sendIsland).circular, isTrue);
    final sendBefore = tester.getRect(sendIsland);
    expect(tester.getRect(inputIsland).right, lessThan(sendBefore.left));
    expect(
      tester.getRect(find.byType(ListView)).bottom,
      greaterThan(sendBefore.bottom),
    );
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).bottomNavigationBar,
      isNull,
    );

    await tester.tap(parent);
    await tester.pump();
    expect(tester.widget<TextField>(field).decoration!.hintText, '回复 小天');
    await tester.tap(find.byTooltip('取消回复'));
    await tester.pump();
    expect(tester.widget<TextField>(field).decoration!.hintText, '写评论...');
    await tester.tap(parent);
    await tester.pump();
    await tester.enterText(field, '这是一条回复');
    tester.view.viewInsets = FakeViewPadding(
      bottom: 200 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.resetViewInsets);
    await tester.pump();
    expect(
      tester.getRect(sendIsland).bottom,
      closeTo(sendBefore.bottom - 200, 1),
    );

    await tester.runAsync(() async {
      await tester.tap(send);
      await tester.pump();
    });
    await until(() => saved);
    await tester.runAsync(() async {
      final rows = await DBManager().queryPostComments(postId);
      final reply = rows.singleWhere((row) => row['content'] == '这是一条回复');
      expect(reply['parent_id'], 'parent');
    });
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
  });
}
