import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skytide/chat_look.dart';
import 'package:skytide/chat_look_page.dart';
import 'package:skytide/chat_look_widgets.dart';
import 'package:skytide/chat_room_components.dart';
import 'package:skytide/db.dart';
import 'package:skytide/reply_footer_card.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_liquid_glass.dart';
import 'package:skytide/tide_satin_glass.dart';
import 'package:skytide/tide_live_glass.dart';
import 'package:skytide/ui_chat_room.dart';
import 'package:skytide/ui_components.dart';

import 'support/chat_room_channels.dart';
import 'support/sqlite_bridge.dart';

const _transcript = '在干嘛呢？在忙吗。';
const _thought = '今天的天空真美。';
const _filename = '旅行计划.pdf';

void main() {
  testWidgets(
    'chat header uses the wallpaper behind it, not the room palette',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockChatRoomAudioChannels();
      const bot = <String, dynamic>{'id': 'header-color-bot', 'name': '伊伊'};
      final theme = TideTheme();
      addTearDown(theme.dispose);
      final sqlite = SqliteBridge();
      const top = Color(0xFF20242A);
      await tester.runAsync(() async {
        final dir = await Directory.systemTemp.createTemp(
          'skytide-chat-header-',
        );
        final file = File('${dir.path}/wallpaper.png');
        addTearDown(() async {
          await file.delete();
          await dir.delete();
        });
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)
          ..drawColor(const Color(0xFFEACCB9), BlendMode.src);
        canvas.drawRect(
          const Rect.fromLTWH(0, 0, 100, 24),
          Paint()..color = top,
        );
        final picture = recorder.endRecording();
        final image = await picture.toImage(100, 200);
        try {
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!;
          await file.writeAsBytes(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          );
        } finally {
          image.dispose();
          picture.dispose();
        }
        SharedPreferences.setMockInitialValues({
          'chat_bg_header-color-bot': file.path,
        });
        await sqlite.open();
        addTearDown(sqlite.close);
        await DBManager().insertBot(bot);
        await tester.pumpWidget(
          SkyTideThemeProvider(
            theme: theme,
            child: const MaterialApp(home: ChatRoomPage(botData: bot)),
          ),
        );
      });

      final header = find.byType(SkyTideChatHeaderSurface);
      Color background() =>
          tester.widget<SkyTideChatHeaderSurface>(header).background;
      for (var i = 0; i < 100 && background() != top; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(background(), top);
      final foreground = chatLookHeaderForeground(theme, top);
      expect(tester.widget<Text>(find.text('伊伊')).style?.color, foreground);
      expect(
        tester.widget<Icon>(find.byIcon(Icons.settings_rounded)).color,
        foreground.withValues(alpha: .72),
      );
      final overlay = find.ancestor(
        of: header,
        matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
      );
      expect(
        tester
            .widgetList<AnnotatedRegion<SystemUiOverlayStyle>>(overlay)
            .first
            .value
            .statusBarIconBrightness,
        Brightness.light,
      );
    },
  );

  test(
    'avatar settings round trip, reset independently and inherit defaults',
    () {
      final look = ChatLook.defaults
          .withMetric(ChatLookMetric.bubbleRadius, 20)
          .withMetric(ChatLookMetric.avatarSize, 100)
          .withMetric(ChatLookMetric.avatarRoundness, 40)
          .withMetric(ChatLookMetric.avatarGap, 9)
          .withAvatarPosition(ChatAvatarPosition.besideBottom)
          .withAvatarVisibility(ChatAvatarVisibility.hide);
      final decoded = ChatLook.decode(look.encode());
      expect(decoded.encode(), look.encode());
      expect(decoded.size(ChatLookMetric.avatarSize), 64);
      expect(decoded.avatarVisibility.resolve(true), isFalse);
      final reset = decoded.resetPart(ChatLookPart.avatar);
      expect(reset.affects(ChatLookPart.avatar), isFalse);
      expect(reset.avatarPosition, ChatAvatarPosition.above);
      expect(reset.avatarVisibility.resolve(false), isFalse);
      expect(reset.avatarVisibility.resolve(true), isTrue);
      expect(reset.size(ChatLookMetric.avatarSize), 28);
      expect(reset.size(ChatLookMetric.bubbleRadius), 20);
    },
  );

  testWidgets(
    'avatar settings use the live layout and load the profile photo',
    (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockChatRoomAudioChannels();
      SharedPreferences.setMockInitialValues({});
      const logo = 'assets/images/logo.png';
      final profilePath = File(logo).absolute.path;
      const bot = <String, dynamic>{'id': 'avatar-layout-bot', 'name': '小天'};
      final sqlite = SqliteBridge();
      final theme = TideTheme();
      addTearDown(theme.dispose);
      await tester.runAsync(() async {
        await sqlite.open();
        addTearDown(sqlite.close);
        await DBManager().insertBot(bot);
        await DBManager().setKV('user_avatar', profilePath);
        await DBManager().setKV('show_chat_avatar', 'false');
        await DBManager().setKV('show_message_time', 'false');
        final database = await DBManager().database;
        for (final (i, role, text) in [
          (0, 'assistant', '今天天气很好。天空很美！'),
          (1, 'user', '是啊，和你一样。'),
          (2, 'user', '出门走走吧。'),
        ]) {
          await database.insert('chat_history', {
            'id': 'avatar-layout-$i',
            'bot_id': bot['id'],
            'role': role,
            'type': 'text',
            'content': text,
            'timestamp': DateTime.now().millisecondsSinceEpoch + i,
          });
        }
        await tester.pumpWidget(
          SkyTideThemeProvider(
            theme: theme,
            child: const MaterialApp(home: ChatRoomPage(botData: bot)),
          ),
        );
      });

      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        await tester.pumpAndSettle();
        expect(finder, findsWidgets);
      }

      final live = find.byType(SkyTideChatMessageAvatar);
      final preview = find.byKey(const ValueKey('chat-look-preview'));
      final previewAvatars = find.descendant(of: preview, matching: live);
      final roomContext = tester.element(find.byType(ChatRoomPage));
      Future<void> openAvatarEditor() async {
        Navigator.of(
          roomContext,
        ).push<void>(MaterialPageRoute(builder: (_) => const ChatLookPage()));
        await tester.pumpAndSettle();
        final categories = find.byKey(const ValueKey('chat-look-categories'));
        final chip = find.byKey(const ValueKey(ChatLookPart.avatar));
        final carousel = find.descendant(
          of: categories,
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(chip, 120, scrollable: carousel);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
      }

      Finder forSender(Finder scope, {required bool outgoing}) =>
          find.descendant(
            of: scope,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is SkyTideChatMessageAvatar &&
                  widget.outgoing == outgoing,
            ),
          );
      Finder face(Finder layout) =>
          find.descendant(of: layout, matching: find.byType(SkyTideAvatar));
      Finder textBubble(Finder layout) =>
          find.descendant(of: layout, matching: find.byType(SkyTideChatBubble));
      Map<String, Object> avatarLayout(Finder layout) {
        final avatar = face(layout);
        final imageRect = tester.getRect(avatar);
        final bubbleRect = tester.getRect(textBubble(layout));
        final outgoing = tester
            .widget<SkyTideChatMessageAvatar>(layout)
            .outgoing;
        final clip = tester.widget<ClipRRect>(
          find.descendant(of: avatar, matching: find.byType(ClipRRect)),
        );
        return {
          'size': imageRect.size,
          'roundness': clip.borderRadius,
          'sideGap': outgoing
              ? imageRect.left - bubbleRect.right
              : bubbleRect.left - imageRect.right,
          'centerOffset': imageRect.center.dy - bubbleRect.center.dy,
        };
      }

      await waitFor(find.text('出门走走吧。', findRichText: true));
      expect(live, findsNothing);
      await openAvatarEditor();
      final incomingPreview = forSender(preview, outgoing: false);
      final outgoingPreview = forSender(preview, outgoing: true);
      expect(
        tester.widget<SkyTideAvatar>(face(incomingPreview)).image,
        const AssetImage(logo),
      );
      final profileImage = find.descendant(
        of: face(outgoingPreview),
        matching: find.byWidgetPredicate(
          (widget) => widget is Image && widget.image is FileImage,
        ),
      );
      await waitFor(profileImage);
      expect(
        (tester.widget<Image>(profileImage).image as FileImage).file.path,
        profilePath,
      );
      expect(
        tester.getBottomLeft(face(incomingPreview)).dy,
        lessThan(tester.getTopLeft(textBubble(incomingPreview)).dy),
      );

      for (final (metric, value) in [
        (ChatLookMetric.avatarSize, 46.0),
        (ChatLookMetric.avatarRoundness, 40.0),
        (ChatLookMetric.avatarGap, 12.0),
      ]) {
        tester.widget<Slider>(find.byKey(ValueKey(metric))).onChanged!(value);
        await tester.pump();
      }
      Future<void> tapOption(String label) async {
        final option = find.text(label);
        await tester.ensureVisible(option);
        await tester.pumpAndSettle();
        await tester.tap(option);
        await tester.pumpAndSettle();
      }

      await tapOption('侧边居中');
      await tapOption('隐藏头像');
      expect(previewAvatars, findsNothing);
      await tapOption('显示头像');
      expect(previewAvatars, findsNWidgets(2));
      final incomingLayout = avatarLayout(incomingPreview);
      final outgoingLayout = avatarLayout(outgoingPreview);
      for (final layout in [incomingLayout, outgoingLayout]) {
        expect(layout['size'], const Size.square(46));
        expect(layout['roundness'], BorderRadius.circular(9.2));
        expect(layout['sideGap'], closeTo(12, .01));
        expect(layout['centerOffset'], closeTo(0, .01));
      }

      await tester.runAsync(() async {
        await tester.tap(find.text('应用到 SkyTide'));
        for (
          var i = 0;
          i < 100 && !theme.chatLook.affects(ChatLookPart.avatar);
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(
          ChatLook.decode(
            await DBManager().getKV(ChatLook.storageKey),
          ).encode(),
          theme.chatLook.encode(),
        );
      });
      await tester.pumpAndSettle();
      expect(
        live,
        findsNWidgets(2),
      ); // Same-sender groups still share one avatar.
      expect(
        avatarLayout(forSender(find.byType(ChatRoomPage), outgoing: false)),
        incomingLayout,
      );
      expect(
        avatarLayout(forSender(find.byType(ChatRoomPage), outgoing: true)),
        outgoingLayout,
      );

      await tester.runAsync(() => DBManager().setKV('user_avatar', ''));
      await openAvatarEditor();
      final fallback = find.descendant(
        of: face(forSender(preview, outgoing: true)),
        matching: find.text('我'),
      );
      await waitFor(fallback);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => DBManager().getBotData(bot['id'] as String));
    },
  );

  testWidgets('colored reply footer renders once and can be deleted independently', (
    tester,
  ) async {
    mockChatRoomAudioChannels();
    SharedPreferences.setMockInitialValues({});
    const bot = <String, dynamic>{'id': 'footer-bot', 'name': '小天'};
    final sqlite = SqliteBridge();
    final theme = TideTheme();
    addTearDown(theme.dispose);
    await tester.runAsync(() async {
      await sqlite.open();
      addTearDown(sqlite.close);
      await DBManager().insertBot(bot);
      for (var i = 0; i < 2; i++) {
        await DBManager().insertChatMessage({
          'id': 'footer-segment-$i',
          'bot_id': bot['id'],
          'role': 'assistant',
          'type': 'text',
          'content': '第 ${i + 1} 段',
          'reply_group_id': 'footer-group',
          'timestamp': DateTime.now().millisecondsSinceEpoch + i,
          if (i == 1)
            'reply_display_json':
                '{"usage":{"totalTokens":50},"footers":["缓存未知",'
                '{"type":"card","title":"原生卡片","width":190,"transparent":true},'
                '{"text":"合计 50 Token","color":"#3978C5"},'
                '{"type":"web","entry":"web/footer.html","pluginId":"missing.plugin",'
                '"pluginVersion":"1.0.0","text":"Web 备用文字","width":190,"height":60}]}',
        }, publishEvent: false);
      }
      await tester.pumpWidget(
        SkyTideThemeProvider(
          theme: theme,
          child: const MaterialApp(home: ChatRoomPage(botData: bot)),
        ),
      );
    });
    final footer = find.text('合计 50 Token');
    for (var i = 0; i < 100 && footer.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    final first = find.text('第 1 段', findRichText: true);
    final last = find.text('第 2 段', findRichText: true);
    expect(first, findsOneWidget);
    expect(last, findsOneWidget);
    expect(footer, findsOneWidget);
    expect(tester.widget<Text>(footer).style?.color, const Color(0xff3978c5));
    final card = find.byType(ChatReplyFooterCard);
    expect(card, findsNWidgets(2));
    expect(tester.getSize(card.last), const Size(190, 60));
    expect(
      tester.getTopLeft(find.text('原生卡片')).dy,
      lessThan(tester.getTopLeft(footer).dy),
    );
    expect(
      tester.getTopLeft(find.text('Web 备用文字')).dy,
      greaterThan(tester.getTopLeft(footer).dy),
    );
    expect(
      tester.getTopLeft(footer).dy,
      greaterThan(tester.getBottomLeft(last).dy),
    );
    await tester.longPress(footer);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('删除页脚'));
      for (var i = 0; i < 100 && footer.evaluate().isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(
        await DBManager().getMessageReplyUsage(
          'footer-bot',
          'footer-segment-0',
        ),
        {'totalTokens': 50},
      );
      final saved = await DBManager().getMessageById('footer-segment-1');
      expect(
        (jsonDecode(saved?['reply_display_json'] as String)['footers'] as List)
            .map((item) => item is String ? item : item['type']),
        ['缓存未知', 'card', 'web'],
      );
    });
    await tester.pumpAndSettle();
    expect(footer, findsNothing);
    expect(find.text('缓存未知'), findsOneWidget);
    expect(first, findsOneWidget);
    expect(last, findsOneWidget);
    final native = find.text('原生卡片');
    await tester.longPress(native);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('删除页脚'));
      for (var i = 0; i < 100 && native.evaluate().isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
        await tester.pump(const Duration(milliseconds: 16));
      }
    });
    await tester.pumpAndSettle();
    expect(native, findsNothing);
    expect(find.text('Web 备用文字'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    // Drain the room's queued SQLite reads (including the call banner) before
    // the bridge tear-down closes the database and its worker.
    await tester.runAsync(() => DBManager().getBotData(bot['id'] as String));
  });

  test(
    'voice transcription settings are backward compatible and reset with voice',
    () {
      final legacy = ChatLook.defaults.withMetric(
        ChatLookMetric.voiceTextSize,
        18,
      );
      expect(ChatLook.decode(legacy.encode()).voiceTranscriptTextSize, 18);
      final look = legacy
          .withMetric(ChatLookMetric.voiceTranscriptTextSize, 21)
          .withMetric(ChatLookMetric.voiceTranscriptLineHeight, 1.8)
          .withColor(ChatLookColor.voiceTranscriptText, Colors.orange)
          .withVoiceTranscriptBold(true);
      expect(ChatLook.decode(look.encode()).encode(), look.encode());
      expect(look.voiceTranscriptTextSize, 21);
      expect(look.resetPart(ChatLookPart.voice).isDefault, isTrue);
      expect(ChatLook.defaults.voiceTranscriptTextSize, 13);
    },
  );

  testWidgets(
    'editor and actual room render the same four customized components',
    (tester) async {
      tester.view.physicalSize = const Size(400, 790);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      mockChatRoomAudioChannels();
      SharedPreferences.setMockInitialValues({});
      const bot = <String, dynamic>{'id': 'appearance-bot', 'name': '小天'};
      final sqlite = SqliteBridge();
      final theme = TideTheme();
      addTearDown(theme.dispose);
      await tester.runAsync(() async {
        await sqlite.open();
        addTearDown(sqlite.close);
        await DBManager().insertBot(bot);
        final database = await DBManager().database;
        await database.transaction((txn) async {
          for (final (id, type, content, path, seconds) in [
            ('thought', 'inner_thought', _thought, null, null),
            ('voice', 'audio', _transcript, 'voice.m4a', 5),
            ('file', 'document', '', _filename, null),
          ]) {
            await txn.insert('chat_history', {
              'id': id,
              'bot_id': bot['id'],
              'role': 'assistant',
              'type': type,
              'content': content,
              'file_path': path,
              'duration': seconds,
              'timestamp': DateTime.now().millisecondsSinceEpoch,
            });
          }
        });
        await tester.pumpWidget(
          SkyTideThemeProvider(
            theme: theme,
            child: const MaterialApp(home: ChatRoomPage(botData: bot)),
          ),
        );
      });

      final liveVoice = find.byType(SkyTideVoiceBubble);
      for (var i = 0; i < 100 && liveVoice.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(liveVoice, findsOneWidget);
      await tester.pumpAndSettle();
      Navigator.of(
        tester.element(find.byType(ChatRoomPage)),
      ).push<void>(MaterialPageRoute(builder: (_) => const ChatLookPage()));
      await tester.pumpAndSettle();

      final categories = find.byKey(const ValueKey('chat-look-categories'));
      final categoryScroll = find
          .descendant(of: categories, matching: find.byType(Scrollable))
          .first;
      Future<void> selectPart(ChatLookPart part) async {
        final chip = find.byKey(ValueKey(part));
        if (chip.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            chip,
            100,
            scrollable: categoryScroll,
          );
        }
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(tester.element(chip), alignment: .5);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
      }

      Future<void> tapSetting(Finder action) async {
        await tester.ensureVisible(action);
        await tester.pumpAndSettle();
        await tester.tap(action);
        await tester.pumpAndSettle();
      }

      Future<void> setMetric(ChatLookMetric metric, double value) async {
        tester.widget<Slider>(find.byKey(ValueKey(metric))).onChanged!(value);
        await tester.pump();
      }

      final preview = find.byKey(const ValueKey('chat-look-preview'));
      final types = <ChatLookPart, Type>{
        ChatLookPart.thought: ChatThoughtBubble,
        ChatLookPart.voice: SkyTideVoiceBubble,
        ChatLookPart.file: ChatFileBubble,
        ChatLookPart.composer: SkyTideComposerIsland,
      };
      final snapshots = <ChatLookPart, Map<String, Object?>>{};

      Map<String, Object?> snapshot(ChatLookPart part, Finder component) {
        Finder inside(Finder match) =>
            find.descendant(of: component, matching: match);
        final glass = tester.widget<TideLiquidGlass>(
          inside(find.byType(TideLiquidGlass)),
        );
        final settings = tester
            .widget<TideLiveGlass>(inside(find.byType(TideLiveGlass)))
            .settings;
        final optics = (
          settings.blur,
          settings.thickness,
          settings.refractiveIndex,
          settings.fresnelStrength,
        );
        final box = glass.child as Container;
        TextStyle? textStyle(String text) =>
            tester.widget<Text>(inside(find.text(text))).style;
        if (part == ChatLookPart.composer) {
          final field = tester.widget<TextField>(
            inside(find.byType(TextField)),
          );
          expect(inside(find.byTooltip('图片和文件')), findsOneWidget);
          expect(inside(find.byTooltip('表情')), findsOneWidget);
          expect(inside(find.byTooltip('录音')), findsOneWidget);
          return {
            'radius': glass.radius,
            'padding': box.padding,
            'tint': glass.tint,
            'optics': optics,
            'text': field.style,
            'hint': field.decoration?.hintStyle,
          };
        }
        return {
          'radius': glass.radius,
          'padding': box.padding,
          'tint': glass.tint,
          'optics': optics,
          'border': (box.decoration as BoxDecoration).border,
          'text': textStyle(switch (part) {
            ChatLookPart.thought => _thought,
            ChatLookPart.voice => _transcript,
            ChatLookPart.file => _filename,
            _ => throw StateError('Unexpected part'),
          }),
          if (part == ChatLookPart.voice) 'time': textStyle('00:05'),
        };
      }

      for (final entry in types.entries) {
        final part = entry.key;
        await selectPart(part);
        final component = find.descendant(
          of: preview,
          matching: find.byType(entry.value),
        );
        expect(component, findsOneWidget);
        await setMetric(ChatLookMetric.values.byName('${part.name}Radius'), 25);
        await setMetric(
          ChatLookMetric.values.byName('${part.name}Padding'),
          14,
        );
        await setMetric(
          ChatLookMetric.values.byName('${part.name}TextSize'),
          18,
        );
        await tester.pump();
        await tapSetting(find.text('描边'));
        await tapSetting(find.text('液态玻璃'));
        for (final (label, value) in [
          ('模糊', 3.0),
          ('厚度', 1.25),
          ('折射', 1.2),
          ('边缘高光', .5),
        ]) {
          tester.widget<Slider>(find.byKey(ValueKey(label))).onChanged!(value);
          await tester.pump();
        }
        final (blur, thickness, refraction, highlight) =
            snapshot(part, component)['optics']
                as (double, double, double, double);
        expect(blur, closeTo(1.8, .0001));
        expect(thickness, 25);
        expect(refraction, closeTo(1.504, .0001));
        expect(highlight, closeTo(.475, .0001));
        if (part == ChatLookPart.voice) {
          expect(
            tester.widget<SkyTideVoiceBubble>(component).duration.inSeconds,
            5,
          );
          final transcript = find.text(_transcript);
          expect(transcript, findsOneWidget);
          final viewport = find.descendant(
            of: preview,
            matching: find.byType(SingleChildScrollView),
          );
          expect(
            tester.getRect(transcript).intersect(tester.getRect(viewport)),
            tester.getRect(transcript),
          );
          await setMetric(ChatLookMetric.voiceTranscriptTextSize, 22);
          await setMetric(ChatLookMetric.voiceTranscriptLineHeight, 1.8);
          await tester.pump();
          await tapSetting(find.text('转写加粗'));
          await tapSetting(find.text('转写文字颜色'));
          final dialog = find.byType(TideAlertDialog);
          await tester.enterText(
            find.descendant(of: dialog, matching: find.byType(TextField)),
            'FF8020',
          );
          await tester.pump();
          await tester.tap(find.text('选用颜色'));
          await tester.pumpAndSettle();
        }
        final signature = snapshot(part, component);
        expect(signature['radius'], 25);
        expect(signature['padding'], const EdgeInsets.all(14));
        expect(
          (signature['text'] as TextStyle).fontSize,
          part == ChatLookPart.voice ? 22 : 18,
        );
        if (part == ChatLookPart.voice) {
          final style = signature['text'] as TextStyle;
          expect(style.height, 1.8);
          expect(style.fontWeight, FontWeight.w700);
          expect(style.color, const Color(0xFFFF8020));
          expect((signature['time'] as TextStyle).fontSize, 18);
        }
        snapshots[part] = signature;
      }
      expect(theme.chatLook.isDefault, isTrue);

      await selectPart(ChatLookPart.thought);
      await tapSetting(find.text('磨砂玻璃'));
      TideSatinGlassBackdrop satinOf(Finder component) =>
          tester.widget<TideSatinGlassBackdrop>(
            find.descendant(
              of: component,
              matching: find.byType(TideSatinGlassBackdrop),
            ),
          );
      final satinPreview = satinOf(
        find.descendant(of: preview, matching: find.byType(ChatThoughtBubble)),
      );

      await tester.runAsync(() async {
        await tester.tap(find.text('应用到 SkyTide'));
        for (var i = 0; i < 100 && !theme.chatLook.voiceTranscriptBold; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(theme.chatLook.voiceTranscriptBold, isTrue);
        expect(
          await DBManager().getKV(ChatLook.storageKey),
          theme.chatLook.encode(),
        );
      });
      await tester.pumpAndSettle();
      expect(find.byType(ChatLookPage), findsNothing);
      await tester.tap(find.text('内心独白'));
      await tester.pumpAndSettle();
      for (final entry in types.entries) {
        if (entry.key == ChatLookPart.thought) {
          final applied = satinOf(find.byType(entry.value));
          expect(applied.radius, satinPreview.radius);
          expect(applied.tint, satinPreview.tint);
          expect(applied.softenTint, satinPreview.softenTint);
          continue;
        }
        expect(
          snapshot(entry.key, find.byType(entry.value)),
          snapshots[entry.key],
        );
      }
      expect(tester.takeException(), isNull);
      await tester.runAsync(() => tester.pumpWidget(const SizedBox()));
    },
  );
}
