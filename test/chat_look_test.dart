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
import 'package:skytide/tide_glass_controls.dart';
import 'package:skytide/tide_glass_island.dart';
import 'package:skytide/tide_glass_tuning.dart';
import 'package:skytide/tide_live_glass.dart';
import 'package:skytide/tide_liquid_glass.dart';
import 'package:skytide/tide_satin_glass.dart';
import 'package:skytide/ui_components.dart';

import 'support/sqlite_bridge.dart';

Widget _app(TideTheme theme, Widget page) => SkyTideThemeProvider(
  theme: theme,
  child: MaterialApp(home: page),
);

class _NoGlassTheme extends TideTheme {
  @override
  bool get enableLiquidGlass => false;
}

void main() {
  test('part glass settings survive JSON, clamp, and reset independently', () {
    final look = ChatLook.decode(
      '{"bubble.material":"liquid","bubble.glass":{"blur":99,"thickness":0,'
      '"refraction":"bad","highlight":-1},"voice.glass":{"blur":2},'
      '"image.glass":{"blur":4}}',
    );
    expect(look.glassTuning(ChatLookPart.bubble)?.toJson(), {
      'blur': 5,
      'thickness': .4,
      'refraction': 1,
      'highlight': 0,
    });
    expect(look.glassTuning(ChatLookPart.voice)?.blur, 2);
    expect(look.glassTuning(ChatLookPart.image), isNull);
    expect(look.glassTuning(ChatLookPart.header), isNull);
    expect(ChatLook.decode(look.encode()).encode(), look.encode());
    final reset = look.resetPart(ChatLookPart.bubble);
    expect(reset.glassTuning(ChatLookPart.bubble), isNull);
    expect(reset.glassTuning(ChatLookPart.voice)?.blur, 2);
    expect(
      look
          .withMaterial(ChatLookPart.bubble, ChatLookMaterial.inherit)
          .affects(ChatLookPart.bubble),
      isFalse,
    );
  });

  testWidgets('liquid controls work independently on every supported part', (
    tester,
  ) async {
    final theme = TideTheme();
    theme.configureBackgroundPreview(
      theme,
      path: '',
      opacity: .42,
      enableLiquidGlass: true,
      glassTuning: const TideGlassTuning(blur: 2),
    );
    await tester.pumpWidget(_app(theme, const ChatLookPage()));
    final preview = find.byKey(const ValueKey('chat-look-preview'));
    final lenses = find.descendant(
      of: preview,
      matching: find.byType(TideLiveGlass),
    );
    final controls = find.byType(TideGlassControls);
    final blur = find.descendant(
      of: controls,
      matching: find.byKey(const ValueKey('模糊')),
    );
    final categoryList = find.byKey(const ValueKey('chat-look-categories'));
    final carousel = find.descendant(
      of: categoryList,
      matching: find.byType(Scrollable),
    );

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    final parts = ChatLookPart.values.where((part) => part.supportsMaterial);
    for (final (index, part) in parts.indexed) {
      final option = find.descendant(
        of: categoryList,
        matching: find.byKey(ValueKey(part)),
      );
      if (option.evaluate().isEmpty) {
        await tester.scrollUntilVisible(option, 100, scrollable: carousel);
      }
      await Scrollable.ensureVisible(tester.element(option), alignment: .5);
      await tester.pumpAndSettle();
      await tap(option);
      expect(controls, findsNothing, reason: part.name);
      await tap(find.text('液态玻璃'));
      expect(tester.widget<Slider>(blur).value, 2);
      final value = 2.5 + index * .25;
      tester.widget<Slider>(blur).onChanged!(value);
      await tester.pump();
      expect(tester.widget<Slider>(blur).value, value);
      expect(
        tester
            .widgetList<TideLiveGlass>(lenses)
            .map((lens) => lens.settings.blur),
        contains(closeTo(.6 * value, .0001)),
        reason: part.name,
      );
      await tap(find.text('实色'));
      expect(controls, findsNothing);
      await tap(find.text('液态玻璃'));
      expect(tester.widget<Slider>(blur).value, value);
      if (part == ChatLookPart.composer) {
        await tap(find.text('跟随全局玻璃效果'));
        expect(tester.widget<Slider>(blur).value, 2);
        expect(
          tester
              .widgetList<TideLiveGlass>(lenses)
              .map((lens) => lens.settings.blur),
          contains(closeTo(1.2, .0001)),
        );
      }
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'global disable keeps explicit liquid appearance saved but renders solid surfaces',
    (tester) async {
      final theme = _NoGlassTheme();
      final look = ChatLook.defaults.withMaterial(
        ChatLookPart.bubble,
        ChatLookMaterial.liquid,
      );
      theme.configureChatLookPreview(theme, look);
      await tester.pumpWidget(
        _app(
          theme,
          const Scaffold(
            body: SkyTideChatBubble(outgoing: true, child: Text('sample')),
          ),
        ),
      );
      expect(theme.enableLiquidGlass, isFalse);
      expect(theme.useDockLiquidGlass, isTrue);
      expect(
        theme.chatLook.material(ChatLookPart.bubble),
        ChatLookMaterial.liquid,
      );
      expect(find.byType(TideLiquidGlass), findsNothing);
      final surface = find.descendant(
        of: find.byType(SkyTideChatBubble),
        matching: find.byType(Container),
      );
      expect(
        (tester.widget<Container>(surface).decoration! as BoxDecoration)
            .color!
            .a,
        1,
      );
    },
  );

  testWidgets(
    'new chat surfaces persist and render their own lens and typography',
    (tester) async {
      for (final part in [
        ChatLookPart.thought,
        ChatLookPart.voice,
        ChatLookPart.file,
        ChatLookPart.composer,
      ]) {
        final radius = ChatLookMetric.values.byName('${part.name}Radius');
        final textSize = ChatLookMetric.values.byName('${part.name}TextSize');
        final color = ChatLookColor.values.byName('${part.name}Text');
        final look = ChatLook.defaults
            .withMetric(radius, 23)
            .withMetric(textSize, 19)
            .withColor(color, Colors.orange)
            .withMaterial(part, ChatLookMaterial.liquid);
        final theme = TideTheme();
        theme.configureChatLookPreview(theme, ChatLook.decode(look.encode()));
        await tester.pumpWidget(
          _app(
            theme,
            Scaffold(
              body: Center(
                child: Builder(
                  builder: (context) => ChatExtraSurface(
                    part: part,
                    decoration: const BoxDecoration(color: Colors.white),
                    child: Text(
                      'sample',
                      style: TextStyle(
                        color: chatExtraForeground(
                          theme,
                          part,
                          Colors.white,
                          Colors.black,
                        ),
                        fontSize: chatExtraTextSize(theme, part, 14),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final lens = tester.widget<TideLiquidGlass>(
          find.byType(TideLiquidGlass),
        );
        expect(lens.radius, 23);
        expect(tester.widget<Text>(find.text('sample')).style!.fontSize, 19);
        expect(
          tester.widget<Text>(find.text('sample')).style!.color,
          const Color(0xffff9800),
        );
        expect(look.resetPart(part).isDefault, isTrue);
        expect(tester.takeException(), isNull);
      }
    },
  );

  test(
    'look round trips sparse overrides, bounds values and isolates reset',
    () {
      final look = ChatLook.defaults
          .withMetric(ChatLookMetric.textSize, 90)
          .withMetric(ChatLookMetric.videoScale, 120)
          .withColor(ChatLookColor.outgoing, const Color(0xFF123456))
          .withMaterial(ChatLookPart.bubble, ChatLookMaterial.satin)
          .withMaterial(ChatLookPart.image, ChatLookMaterial.liquid)
          .withStyle(ChatLookPart.image, ChatLookStyle.fit)
          .withBold(true);
      final loaded = ChatLook.decode(look.encode());
      expect(loaded.encode(), look.encode());
      expect(loaded.material(ChatLookPart.bubble), ChatLookMaterial.satin);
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

  test('retired media materials and invalid styles fall back independently', () {
    final loaded = ChatLook.decode(
      '{"image.material":"liquid","image.style":"fit",'
      '"video.material":"frost","video.videoGap":12,'
      '"header.style":"crop","text.material":"solid","card.material":"liquid"}',
    );
    expect(loaded.material(ChatLookPart.image), ChatLookMaterial.inherit);
    expect(loaded.material(ChatLookPart.video), ChatLookMaterial.inherit);
    expect(loaded.style(ChatLookPart.image), ChatLookStyle.fit);
    expect(loaded.size(ChatLookMetric.videoGap), 12);
    expect(loaded.style(ChatLookPart.header), ChatLookStyle.inherit);
    expect(loaded.material(ChatLookPart.text), ChatLookMaterial.inherit);
    expect(loaded.material(ChatLookPart.card), ChatLookMaterial.liquid);
  });

  testWidgets('customize belongs to the SkyTide preview card only', (
    tester,
  ) async {
    final theme = TideTheme();
    await tester.pumpWidget(_app(theme, const InterfaceThemePage()));
    final customize = find.text('自定义');
    final skyTideCard = find.byKey(
      const ValueKey('interface-style-preview-default'),
    );

    void expectSkyTideAction() {
      expect(customize, findsOneWidget);
      expect(
        find.descendant(of: skyTideCard, matching: customize),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(customize).dy,
        greaterThan(
          tester.getBottomLeft(find.byKey(const ValueKey('default'))).dy,
        ),
      );
    }

    expectSkyTideAction();
    for (final (name, id) in [
      ('微信', 'wechat'),
      ('Telegram', 'telegram'),
      ('QQ', 'qq'),
    ]) {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('interface-style-preview-$id')),
        findsOneWidget,
      );
      expect(skyTideCard, findsNothing);
      expect(customize, findsNothing);
    }

    await tester.tap(find.text('SkyTide'));
    await tester.pumpAndSettle();
    expectSkyTideAction();
  });

  testWidgets(
    'const card and media preview samples rebuild after slider edits',
    (tester) async {
      final theme = TideTheme();
      await tester.pumpWidget(_app(theme, const ChatLookPage()));

      Future<void> open(ChatLookPart part) async {
        final option = find.byKey(ValueKey(part));
        final list = find.byKey(const ValueKey('chat-look-categories'));
        if (option.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            option,
            100,
            scrollable: find.descendant(
              of: list,
              matching: find.byType(Scrollable),
            ),
          );
        }
        await tester.ensureVisible(option);
        await tester.tap(option);
        await tester.pumpAndSettle();
      }

      Future<void> checkWidth({
        required ChatLookPart part,
        required ChatLookMetric metric,
        required Finder sample,
      }) async {
        await open(part);
        final original = tester.getSize(sample).width;
        final slider = find.byKey(ValueKey(metric));
        tester.widget<Slider>(slider).onChanged!(metric.min);
        await tester.pumpAndSettle();
        final smaller = tester.getSize(sample).width;
        expect(smaller, lessThan(original), reason: metric.name);
        tester.widget<Slider>(slider).onChanged!(metric.max);
        await tester.pumpAndSettle();
        expect(
          tester.getSize(sample).width,
          greaterThan(smaller),
          reason: metric.name,
        );
      }

      await checkWidth(
        part: ChatLookPart.card,
        metric: ChatLookMetric.cardWidth,
        sample: find.byType(ChatLookCard),
      );
      await checkWidth(
        part: ChatLookPart.image,
        metric: ChatLookMetric.imageScale,
        sample: find.byType(ChatImageFrame),
      );
      await checkWidth(
        part: ChatLookPart.video,
        metric: ChatLookMetric.videoScale,
        sample: find.byType(ChatVideoThumbnail),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('single line preview reacts to line height and weight', (
    tester,
  ) async {
    final theme = TideTheme();
    await tester.pumpWidget(_app(theme, const ChatLookPage()));
    await tester.tap(find.byKey(const ValueKey(ChatLookPart.text)));
    await tester.pumpAndSettle();
    final line = find.text('是啊，和你一样。');
    final initialHeight = tester.getSize(line).height;
    final height = find.byKey(const ValueKey(ChatLookMetric.textHeight));
    tester.widget<Slider>(height).onChanged!(2.2);
    await tester.pumpAndSettle();
    expect(tester.getSize(line).height, greaterThan(initialHeight));
    tester
        .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, '加粗'))
        .onChanged!(true);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(line).style!.fontWeight, FontWeight.w700);
  });

  testWidgets('all glass-capable parts use a visible material layer', (
    tester,
  ) async {
    final theme = TideTheme();
    const tint = Color(0xFF2468AC);
    final surfaceKey = GlobalKey();
    for (final part in ChatLookPart.values.where((p) => p.supportsMaterial)) {
      for (final material in ChatLookMaterial.values) {
        theme.configureChatLookPreview(
          theme,
          ChatLook.defaults
              .withMaterial(part, material)
              .withStyle(part, ChatLookStyle.outline),
        );
        await tester.pumpWidget(
          _app(
            theme,
            Scaffold(
              body: Builder(
                builder: (context) => KeyedSubtree(
                  key: surfaceKey,
                  child: chatLookSurface(
                    context,
                    part,
                    decoration: BoxDecoration(
                      color: tint.withValues(alpha: .74),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: const SizedBox(width: 120, height: 44),
                  ),
                ),
              ),
            ),
          ),
        );
        final surface = find.byKey(surfaceKey);
        final fill =
            tester
                    .widget<Container>(
                      find
                          .descendant(
                            of: surface,
                            matching: find.byType(Container),
                          )
                          .last,
                    )
                    .decoration!
                as BoxDecoration;
        final lens = find.descendant(
          of: surface,
          matching: find.byType(TideLiquidGlass),
        );
        expect(
          fill.color!.a,
          closeTo(switch (material) {
            ChatLookMaterial.inherit => .74,
            ChatLookMaterial.solid => 1,
            ChatLookMaterial.frost => .46,
            ChatLookMaterial.satin => 0,
            ChatLookMaterial.liquid => 0,
          }, .001),
        );
        expect(fill.border, isNotNull);
        final satin = find.descendant(
          of: surface,
          matching: find.byType(TideSatinGlassBackdrop),
        );
        if (material == ChatLookMaterial.satin) {
          expect(
            tester.widget<TideSatinGlassBackdrop>(satin).radius,
            BorderRadius.circular(13),
          );
        } else {
          expect(satin, findsNothing);
        }
        if (material == ChatLookMaterial.liquid) {
          expect(tester.widget<TideLiquidGlass>(lens).radius, 13);
        } else {
          expect(lens, findsNothing);
        }
      }
    }
  });

  testWidgets(
    'editor is reachable, draft is local, and preview has all categories',
    (tester) async {
      final theme = TideTheme();
      final sqlite = SqliteBridge();
      await tester.runAsync(() async {
        await sqlite.open();
        addTearDown(sqlite.close);
        await DBManager().setKV('user_avatar', '');
      });
      await tester.pumpWidget(_app(theme, const InterfaceThemePage()));
      await tester.ensureVisible(find.text('自定义'));
      await tester.tap(find.text('自定义'));
      await tester.pumpAndSettle();
      expect(find.byType(ChatLookPage), findsOneWidget);
      expect(find.byType(SkyTideChatBubble), findsNWidgets(2));
      expect(find.text('小天'), findsOneWidget);
      expect(find.text('今天天气很好。天空很美！'), findsOneWidget);
      expect(find.text('是啊，和你一样。'), findsOneWidget);
      expect(find.textContaining('实时预览'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      final back = find.widgetWithIcon(
        TideGlassIsland,
        Icons.arrow_back_ios_new_rounded,
      );
      final reset = find.ancestor(
        of: find.text('恢复默认'),
        matching: find.byType(TideGlassIsland),
      );
      final preview = find.byKey(const ValueKey('chat-look-preview'));
      expect(tester.getCenter(reset).dy, tester.getCenter(back).dy);
      expect(
        tester.getCenter(reset).dx,
        greaterThan(tester.getCenter(back).dx),
      );
      expect(
        tester.getTopLeft(preview).dy - tester.getBottomLeft(back).dy,
        inInclusiveRange(0, 16),
      );
      expect(tester.widget<TideGlassIsland>(reset).onPressed, isNull);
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
      expect(tester.widget<TideGlassIsland>(reset).onPressed, isNotNull);
      await tester.tap(find.text('恢复默认'));
      await tester.pumpAndSettle();
      expect(tester.widget<Slider>(radius).value, 16);
      expect(tester.widget<TideGlassIsland>(reset).onPressed, isNull);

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
        if (part == ChatLookPart.image) {
          expect(find.byType(ChatImageFrame), findsOneWidget);
          expect(
            tester.widget<ChatImageFrame>(find.byType(ChatImageFrame)).image,
            const AssetImage('assets/images/logo.png'),
          );
        }
        expect(
          find.text('材质'),
          part.supportsMaterial ? findsOneWidget : findsNothing,
        );
        if (part == ChatLookPart.avatar) {
          expect(find.byType(SkyTideChatMessageAvatar), findsNWidgets(2));
          expect(find.text('头像位置'), findsOneWidget);
        }
        if ([
          ChatLookPart.thought,
          ChatLookPart.voice,
          ChatLookPart.file,
          ChatLookPart.composer,
        ].contains(part)) {
          expect(find.byType(ChatExtraSurface), findsOneWidget);
        }
        if (part == ChatLookPart.video)
          expect(find.byType(ChatVideoThumbnail), findsOneWidget);
      }
      await tester.runAsync(() => DBManager().getKV('user_avatar'));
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
      final lens = tester.widget<TideLiquidGlass>(glass.first);
      expect(lens.enabled, isTrue);
      expect(lens.tint, isNotNull);
      expect(
        ((lens.child as Container).decoration! as BoxDecoration).color,
        Colors.transparent,
      );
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
          of: find.byType(TideAlertDialog),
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
