import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skytide/chat_look.dart';
import 'package:skytide/db.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_live_glass.dart';
import 'package:skytide/ui_chat_room.dart';

import 'support/chat_room_channels.dart';
import 'support/sqlite_bridge.dart';

void main() {
  testWidgets('Android overscroll does not filter live chat bubbles', (
    tester,
  ) async {
    const bot = <String, dynamic>{'id': 'glass-chat', 'name': 'Glass test'};
    const listKey = PageStorageKey<String>('chat_messages');
    mockChatRoomAudioChannels();
    SharedPreferences.setMockInitialValues({});
    final sqlite = SqliteBridge();
    final theme = TideTheme();
    var overscrolls = 0;
    addTearDown(theme.dispose);

    await tester.runAsync(() async {
      await sqlite.open();
      addTearDown(sqlite.close);
      await DBManager().insertBot(bot);
      final database = await DBManager().database;
      await database.transaction((txn) async {
        for (var i = 0; i < 16; i++) {
          await txn.insert('chat_history', {
            'id': 'msg-$i',
            'bot_id': bot['id'],
            'role': 'assistant',
            'type': i == 15 ? 'inner_thought' : 'text',
            'content': 'message $i',
            'timestamp': i + 1,
          });
        }
      });
      await tester.pumpWidget(
        SkyTideThemeProvider(
          theme: theme,
          child: MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              platform: TargetPlatform.android,
            ),
            home: NotificationListener<OverscrollNotification>(
              onNotification: (notification) {
                if (notification.metrics.axisDirection == AxisDirection.up) {
                  overscrolls++;
                }
                return false;
              },
              child: const ChatRoomPage(botData: bot),
            ),
          ),
        ),
      );
    });

    final list = find.byKey(listKey);
    for (var i = 0; i < 100 && list.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(list, findsOneWidget);
    final stretch = find.descendant(
      of: list,
      matching: find.byType(StretchingOverscrollIndicator),
    );
    expect(stretch, findsOneWidget);
    ScrollPosition position() => tester
        .state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)).first,
        )
        .position;
    expect(position().maxScrollExtent, greaterThan(150));

    await tester.runAsync(
      () => theme.applyChatLook(
        ChatLook.defaults
            .withMaterial(ChatLookPart.bubble, ChatLookMaterial.liquid)
            .withMaterial(ChatLookPart.thought, ChatLookMaterial.liquid),
      ),
    );
    await tester.pump();
    expect(stretch, findsNothing);

    final glass = find.descendant(
      of: list,
      matching: find.byType(TideLiveGlass),
    );
    expect(glass, findsAtLeastNWidgets(2));
    final drag = await tester.startGesture(tester.getCenter(list));
    await drag.moveBy(const Offset(0, -25));
    await drag.moveBy(const Offset(0, -140));
    await tester.pump(const Duration(milliseconds: 50));
    expect(position().pixels, position().minScrollExtent);
    expect(overscrolls, greaterThan(0));
    expect(stretch, findsNothing);
    expect(glass, findsAtLeastNWidgets(2));
    await drag.moveBy(const Offset(0, 300));
    await tester.pump(const Duration(milliseconds: 50));
    expect(position().pixels, greaterThan(position().minScrollExtent));
    await drag.up();

    await tester.runAsync(() => theme.applyChatLook(ChatLook.defaults));
    await tester.pump();
    expect(stretch, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.runAsync(() => tester.pumpWidget(const SizedBox()));
  });
}
