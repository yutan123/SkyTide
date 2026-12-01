import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/chat_image.dart';
import 'package:skytide/chat_look.dart';
import 'package:skytide/chat_look_page.dart';
import 'package:skytide/chat_look_widgets.dart';
import 'package:skytide/chat_video.dart';
import 'package:skytide/db.dart';
import 'package:skytide/interface_theme_page.dart';
import 'package:skytide/link_preview_cards.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_liquid_glass.dart';

import 'support/sqlite_bridge.dart';

Widget _app(TideTheme theme, Widget page) => SkyTideThemeProvider(
  theme: theme,
  child: MaterialApp(home: page),
);

void main() {
  test(
    'look round trips sparse overrides, bounds values and isolates reset',
    () {
      final look = ChatLook.defaults
          .withMetric(ChatLookMetric.textSize, 90)
          .withMetric(ChatLookMetric.videoScale, 120)
          .withColor(ChatLookColor.outgoing, const Color(0xFF123456))
          .withMaterial(ChatLookPart.image, ChatLookMaterial.liquid)
          .withStyle(ChatLookPart.image, ChatLookStyle.fit)
          .withBold(true);
      final loaded = ChatLook.decode(look.encode());
      expect(loaded.encode(), look.encode());
      expect(loaded.size(ChatLookMetric.textSize), 28);
      expect(loaded.metric(ChatLookMetric.cardRadius), isNull);
      expect(loaded.size(ChatLookMetric.cardRadius, 14), 14);
      expect(
        loaded.resetPart(ChatLookPart.image).material(ChatLookPart.image),
        ChatLookMaterial.inherit,
      );
      expect(loaded.resetPart(ChatLookPart.image).bold, isTrue);
      expect(ChatLook.decode('{invalid').isDefault, isTrue);
      expect(
        ChatLook.decode(
          '{"image.material":"unknown","text.textSize":"bad"}',
        ).isDefault,
        isTrue,
      );
      expect(ChatLook.decode(ChatLook.defaults.encode()).isDefault, isTrue);
    },
  );

  testWidgets(
    'editor is reachable, draft is local, and preview has all six categories',
    (tester) async {
      final theme = TideTheme();
      await tester.pumpWidget(_app(theme, const InterfaceThemePage()));
      await tester.tap(find.text('自定义'));
      await tester.pumpAndSettle();
      expect(find.byType(ChatLookPage), findsOneWidget);
      expect(find.byType(SkyTideChatBubble), findsNWidgets(2));
      final radius = find.byKey(const ValueKey(ChatLookMetric.bubbleRadius));
      final slider = tester.widget<Slider>(radius);
      slider.onChanged!(30);
      await tester.pumpAndSettle();
      final bubble = find.byType(SkyTideChatBubble).first;
      expect(
        TideTheme.of(
          tester.element(bubble),
        ).chatLook.size(ChatLookMetric.bubbleRadius),
        30,
      );
      expect(theme.chatLook.isDefault, isTrue);
      await tester.tap(find.text('恢复默认'));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(radius).value, 16);

      for (final part in ChatLookPart.values.skip(1)) {
        final chip = find.byKey(ValueKey(part));
        final list = find.byKey(const ValueKey('chat-look-categories'));
        if (chip.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            chip,
            100,
            scrollable: find
                .descendant(of: list, matching: find.byType(Scrollable))
                .first,
          );
        }
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(find.text('${part.label}设置'), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (part == ChatLookPart.card)
          expect(find.byType(WebLinkCard), findsOneWidget);
        if (part == ChatLookPart.image)
          expect(find.byType(ChatImageFrame), findsOneWidget);
        if (part == ChatLookPart.video)
          expect(find.byType(ChatVideoThumbnail), findsOneWidget);
      }
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(theme.savedChatLook.isDefault, isTrue);
    },
  );

  testWidgets(
    'narrow preview handles extreme settings and explicit liquid glass without wallpaper',
    (tester) async {
      tester.view.physicalSize = const Size(320, 610);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final theme = TideTheme();
      theme.configureChatLookPreview(
        theme,
        ChatLook.defaults
            .withMetric(ChatLookMetric.bubbleWidth, 40)
            .withMetric(ChatLookMetric.sideInset, 28)
            .withMetric(ChatLookMetric.cardWidth, 65)
            .withMetric(ChatLookMetric.cardPadding, 22)
            .withMaterial(ChatLookPart.bubble, ChatLookMaterial.liquid),
      );
      await tester.pumpWidget(_app(theme, const ChatLookPage()));
      await tester.pumpAndSettle();
      final glass = find.descendant(
        of: find.byType(SkyTideChatBubble),
        matching: find.byType(TideLiquidGlass),
      );
      expect(glass, findsNWidgets(2));
      expect(tester.widget<TideLiquidGlass>(glass.first).enabled, isTrue);
      final category = find.byKey(const ValueKey(ChatLookPart.card));
      await tester.ensureVisible(category);
      await tester.pumpAndSettle();
      await tester.tap(category);
      await tester.pumpAndSettle();
      expect(find.byType(WebLinkCard), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'hex color changes the actual bubble and can be reset to the palette',
    (tester) async {
      final theme = TideTheme();
      await tester.pumpWidget(_app(theme, const ChatLookPage()));
      final action = find.text('我的气泡');
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      await tester.tap(action);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '101820');
      await tester.pump();
      await tester.tap(find.text('选用颜色'));
      await tester.pumpAndSettle();
      final outgoing = find.byWidgetPredicate(
        (widget) => widget is SkyTideChatBubble && widget.outgoing,
      );
      final previewContext = tester.element(outgoing);
      expect(
        chatLookBubbleColor(TideTheme.of(previewContext), true),
        const Color(0xFF101820),
      );
      expect(
        chatLookMessageStyle(TideTheme.of(previewContext), true).color,
        Colors.white,
      );
      await tester.tap(action);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('跟随主题'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        TideTheme.of(previewContext).chatLook.color(ChatLookColor.outgoing),
        isNull,
      );
    },
  );

  test(
    'saving a default draft does not replace the applied legacy look',
    () async {
      final sqlite = SqliteBridge();
      await sqlite.open();
      addTearDown(sqlite.close);
      final oldLook = ChatLook.defaults.withMetric(
        ChatLookMetric.bubbleRadius,
        24,
      );
      await DBManager().insertKV(ChatLook.storageKey, oldLook.encode());
      final theme = TideTheme();
      addTearDown(theme.dispose);
      await theme.loadFromDB();
      expect(theme.savedChatLook.encode(), oldLook.encode());
      expect(theme.chatLook.encode(), oldLook.encode());

      await theme.saveChatLookDraft(ChatLook.defaults);
      expect(theme.interfaceTheme, 'default');
      expect(theme.chatLook.encode(), oldLook.encode());
      final reloaded = TideTheme();
      addTearDown(reloaded.dispose);
      await reloaded.loadFromDB();
      expect(reloaded.savedChatLook.isDefault, isTrue);
      expect(reloaded.chatLook.encode(), oldLook.encode());

      await reloaded.setInterfaceTheme('qq');
      expect(reloaded.chatLook.isDefault, isTrue);
      await reloaded.setInterfaceTheme('default');
      expect(reloaded.chatLook.encode(), oldLook.encode());
    },
  );

  testWidgets(
    'Save keeps WeChat active; reopening restores draft and Apply switches to SkyTide',
    (tester) async {
      final sqlite = SqliteBridge();
      final theme = TideTheme();
      await tester.runAsync(() async {
        await sqlite.open();
        addTearDown(sqlite.close);
        await theme.setInterfaceTheme('wechat');
      });
      await tester.pumpWidget(
        _app(
          theme,
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<bool>(builder: (_) => const ChatLookPage()),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final radius = find.byKey(const ValueKey(ChatLookMetric.bubbleRadius));
      tester.widget<Slider>(radius).onChanged!(24);
      await tester.pump();
      expect(theme.isWechat, isTrue);
      expect(theme.chatLook.isDefault, isTrue);
      await tester.runAsync(() async {
        await tester.tap(find.text('仅保存'));
        for (var i = 0; i < 100 && theme.savedChatLook.isDefault; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(theme.isWechat, isTrue);
        expect(theme.savedChatLook.size(ChatLookMetric.bubbleRadius), 24);
        final reloaded = TideTheme();
        addTearDown(reloaded.dispose);
        await reloaded.loadFromDB();
        expect(reloaded.isWechat, isTrue);
        expect(reloaded.chatLook.isDefault, isTrue);
        expect(reloaded.savedChatLook.size(ChatLookMetric.bubbleRadius), 24);
      });
      await tester.pumpAndSettle();
      expect(find.text('已保存，未应用'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(radius).value, 24);
      await tester.runAsync(() async {
        await tester.tap(find.text('应用到 SkyTide'));
        for (var i = 0; i < 100 && theme.isWechat; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(theme.isWechat, isFalse);
        final reloaded = TideTheme();
        addTearDown(reloaded.dispose);
        await reloaded.loadFromDB();
        expect(reloaded.interfaceTheme, 'default');
        expect(reloaded.chatLook.size(ChatLookMetric.bubbleRadius), 24);
        await reloaded.setInterfaceTheme('qq');
        expect(reloaded.chatLook.isDefault, isTrue);
        expect(reloaded.savedChatLook.size(ChatLookMetric.bubbleRadius), 24);
        await reloaded.setInterfaceTheme('default');
        expect(reloaded.chatLook.size(ChatLookMetric.bubbleRadius), 24);
        await reloaded.applyChatLook(ChatLook.defaults);
        await theme.loadFromDB();
        expect(theme.chatLook.isDefault, isTrue);
      });
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
    },
  );
}
