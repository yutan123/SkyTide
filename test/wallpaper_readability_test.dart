import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/chat_header_color.dart';
import 'package:skytide/chat_look_widgets.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_glass_island.dart';
import 'package:skytide/ui_components.dart';
import 'package:skytide/wallpaper_readability.dart';

void main() {
  const darkInk = Color(0xFF1C1C1E);
  const lightInk = Color(0xFFECEDF0);

  testWidgets('an opaque surface stops wallpaper ink from leaking inside', (
    tester,
  ) async {
    final palette = WallpaperPalette(
      samples: const [Colors.black],
      scrim: Colors.transparent,
      background: Colors.white,
      primary: darkInk,
      secondary: darkInk,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: WallpaperSampleSurface(
          palette: palette,
          child: Builder(
            builder: (context) => Column(
              children: [
                const WallpaperText('玻璃', style: TextStyle(color: darkInk)),
                wallpaperSurfaceText(
                  context,
                  const WallpaperText('实色', style: TextStyle(color: darkInk)),
                  onWallpaper: false,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.widget<Text>(find.text('玻璃')).style!.color, palette.strong);
    expect(tester.widget<Text>(find.text('实色')).style!.color, darkInk);
  });

  for (final brightness in Brightness.values) {
    testWidgets('solid sheets and dialogs keep the base $brightness ink', (
      tester,
    ) async {
      final ink = brightness == Brightness.light ? darkInk : lightInk;
      final wallpaper = brightness == Brightness.light
          ? Colors.black
          : Colors.white;
      final scheme = ColorScheme.fromSeed(
        seedColor: Colors.green,
        brightness: brightness,
      ).copyWith(onSurface: ink);
      final palette = WallpaperPalette(
        samples: [wallpaper],
        scrim: Colors.transparent,
        background: scheme.surface,
        primary: ink,
        secondary: ink,
      );
      Widget labels() => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('默认文字'),
          WallpaperText('正文', style: TextStyle(color: ink)),
          WallpaperText('辅助说明', style: TextStyle(color: ink), secondary: true),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(colorScheme: scheme),
          home: WallpaperSampleSurface(
            palette: palette,
            child: Scaffold(
              body: Builder(
                builder: (context) => Column(
                  children: [
                    WallpaperText('壁纸正文', style: TextStyle(color: ink)),
                    TextButton(
                      onPressed: () => showTideSheet<void>(
                        context: context,
                        child: labels(),
                      ),
                      child: const Text('打开底部弹窗'),
                    ),
                    TextButton(
                      onPressed: () => showTideDialog<void>(
                        context: context,
                        builder: (_) => TideAlertDialog(content: labels()),
                      ),
                      child: const Text('打开对话框'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        tester.widget<Text>(find.text('壁纸正文')).style!.color,
        palette.strong,
      );
      expect(palette.strong, isNot(ink));
      for (final opener in ['打开底部弹窗', '打开对话框']) {
        await tester.tap(find.text(opener));
        await tester.pumpAndSettle();
        for (final name in ['正文', '辅助说明']) {
          expect(tester.widget<Text>(find.text(name)).style!.color, ink);
        }
        final title = find.text('默认文字');
        expect(Theme.of(tester.element(title)).colorScheme.onSurface, ink);
        expect(
          wallpaperContrast(
            DefaultTextStyle.of(tester.element(title)).style.color!,
            scheme.surface,
          ),
          greaterThan(4.5),
        );
        Navigator.of(tester.element(title)).pop();
        await tester.pumpAndSettle();
      }
    });
  }

  testWidgets('only see-through surfaces adapt to the wallpaper', (
    tester,
  ) async {
    for (final wallpaper in [Colors.black, Colors.white]) {
      final palette = WallpaperPalette(
        samples: [wallpaper],
        scrim: Colors.transparent,
        background: Colors.white,
        primary: darkInk,
        secondary: const Color(0xFF888888),
      );
      final tint = (wallpaper == Colors.black ? Colors.white : Colors.black)
          .withValues(alpha: .9);
      await tester.pumpWidget(
        MaterialApp(
          home: WallpaperSampleSurface(
            palette: palette,
            child: Builder(
              builder: (context) => Column(
                children: [
                  const WallpaperText(
                    '辅助',
                    secondary: true,
                    style: TextStyle(color: darkInk),
                  ),
                  wallpaperSurfaceText(
                    context,
                    const WallpaperText(
                      '半透明',
                      style: TextStyle(color: darkInk),
                    ),
                    onWallpaper: true,
                    fill: tint,
                  ),
                  wallpaperSurfaceText(
                    context,
                    const WallpaperText(
                      '实色浅底',
                      style: TextStyle(color: darkInk),
                    ),
                    onWallpaper: true,
                    fill: Colors.white,
                  ),
                  wallpaperSurfaceText(
                    context,
                    const WallpaperText(
                      '实色深底',
                      style: TextStyle(color: lightInk),
                    ),
                    onWallpaper: true,
                    fill: Colors.black,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      Color ink(String label) =>
          tester.widget<Text>(find.text(label)).style!.color!;
      expect(
        wallpaperContrast(ink('辅助'), wallpaper),
        greaterThanOrEqualTo(5.5),
      );
      expect(
        wallpaperContrast(ink('半透明'), Color.alphaBlend(tint, wallpaper)),
        greaterThanOrEqualTo(7),
      );
      expect(ink('实色浅底'), darkInk);
      expect(ink('实色深底'), lightInk);
    }
  });

  test('already readable text retains its exact color', () {
    expect(wallpaperForeground(darkInk, Colors.white), darkInk);
    expect(wallpaperForeground(lightInk, Colors.black), lightInk);
    expect(
      wallpaperLocalTint(darkInk, [Colors.white, const Color(0xFFD0D0D0)]).a,
      0,
    );
  });

  test('gray placeholder is lifted just enough on a solid background', () {
    const gray = Color(0xFF969696);
    final adjusted = wallpaperForeground(gray, Colors.white);
    expect(
      wallpaperContrast(adjusted, Colors.white),
      greaterThanOrEqualTo(4.5),
    );
    expect(adjusted.r, closeTo(adjusted.g, .001));
    expect(adjusted.g, closeTo(adjusted.b, .001));
    expect(adjusted.r, closeTo(.465, .01));
  });

  test('mixed wallpaper gets one neutral tint behind the entire text run', () {
    for (final foreground in [darkInk, lightInk]) {
      final tint = wallpaperLocalTint(foreground, wallpaperUnknownBackdrop);
      expect(
        tint,
        wallpaperLocalTint(foreground, [Colors.white, Colors.black]),
      );
      expect(tint.a, greaterThan(0));
      expect(tint.a, lessThan(.58));
      expect(tint.r, tint.g);
      expect(tint.g, tint.b);
      for (final background in wallpaperUnknownBackdrop) {
        expect(
          wallpaperContrast(foreground, Color.alphaBlend(tint, background)),
          greaterThanOrEqualTo(4.5),
        );
      }
    }
  });

  test('chat toolbar remains readable on midtone wallpaper samples', () {
    final theme = TideTheme();
    addTearDown(theme.dispose);
    for (final color in [
      Colors.black,
      const Color(0xFF777777),
      const Color(0xFF999999),
      Colors.white,
    ]) {
      expect(
        wallpaperContrast(chatLookHeaderForeground(theme, color), color),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  testWidgets('a bright stripe does not take over a dark chat header', (
    tester,
  ) async {
    final sampled = await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('skytide-wallpaper-');
      try {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawRect(
          const Rect.fromLTWH(0, 0, 200, 200),
          Paint()..color = Colors.black,
        );
        canvas.drawRect(
          const Rect.fromLTWH(94, 0, 12, 200),
          Paint()..color = Colors.white,
        );
        final picture = recorder.endRecording();
        final image = await picture.toImage(200, 200);
        try {
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          final file = await File('${dir.path}/wallpaper.png').writeAsBytes(
            png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
          );
          return await sampleChatHeaderColor(
            file.path,
            viewport: const Size(200, 200),
            toolbarCenterY: 28,
          );
        } finally {
          image.dispose();
          picture.dispose();
        }
      } finally {
        if (await File('${dir.path}/wallpaper.png').exists()) {
          await File('${dir.path}/wallpaper.png').delete();
        }
        await dir.delete();
      }
    });
    expect(sampled, Colors.black);
  });

  test('local wallpaper contrast changes ink instead of adding shadows', () {
    final adapted = wallpaperInk(darkInk, [
      ...List.filled(19, const Color(0xff282428)),
      Colors.white,
      Colors.black,
    ]);
    expect(adapted.computeLuminance(), greaterThan(.18));
    expect(
      wallpaperContrast(adapted, const Color(0xff282428)),
      greaterThanOrEqualTo(4.5),
    );
    expect(wallpaperInk(darkInk, List.filled(21, Colors.white)), darkInk);
  });

  testWidgets('wallpaper ink stays unchanged on scroll', (tester) async {
    final bytes = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 200, 100),
        Paint()..color = Colors.white,
      );
      canvas.drawRect(
        const Rect.fromLTWH(0, 100, 200, 100),
        Paint()..color = Colors.black,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(200, 200);
      try {
        final encoded = (await image.toByteData(
          format: ui.ImageByteFormat.png,
        ))!;
        return encoded.buffer.asUint8List(
          encoded.offsetInBytes,
          encoded.lengthInBytes,
        );
      } finally {
        image.dispose();
        picture.dispose();
      }
    }))!;
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final wallpaper = MemoryImage(bytes);
    const label = '同一句话保持同一个颜色';
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox.square(
              dimension: 200,
              child: WallpaperSampleSurface(
                image: wallpaper,
                child: SingleChildScrollView(
                  controller: controller,
                  child: const Column(
                    children: [
                      SizedBox(height: 150),
                      WallpaperText(
                        label,
                        style: TextStyle(color: darkInk, fontSize: 17),
                      ),
                      SizedBox(height: 220),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 80; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
        if (tester.widget<Text>(find.text(label)).style!.color != darkInk)
          break;
      }
    });
    final nightStyle = tester.widget<Text>(find.text(label)).style!;
    expect(nightStyle.color!.computeLuminance(), greaterThan(.17));
    expect(nightStyle.fontSize, 17);
    expect(nightStyle.shadows, isNull);
    controller.jumpTo(100);
    await tester.pumpAndSettle();
    final dayStyle = tester.widget<Text>(find.text(label)).style!;
    expect(dayStyle.color, nightStyle.color);
    expect(dayStyle.shadows, isNull);
  });

  testWidgets('normal surfaces stay unchanged; local wallpaper is supported', (
    tester,
  ) async {
    final theme = TideTheme();
    addTearDown(theme.dispose);
    expect(theme.readableWallpaperTint(darkInk).a, 0);
    expect(
      theme.readableWallpaperTint(darkInk, localWallpaper: true).a,
      greaterThan(0),
    );
    expect(
      theme
          .readableWallpaperTint(
            darkInk,
            localWallpaper: true,
            fill: Colors.white,
          )
          .a,
      0,
    );
  });

  testWidgets('ordinary labels share the palette across screens', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    final palette = WallpaperPalette(
      samples: List.filled(24, Colors.black),
      scrim: Colors.transparent,
      background: Colors.white,
      primary: darkInk,
      secondary: const Color(0xFF636366),
    );
    expect(wallpaperContrast(palette.strong, Colors.black), greaterThan(4.5));
    expect(wallpaperContrast(palette.weak, Colors.black), greaterThan(4.5));

    Widget page(String title) => Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          Text(title),
          Builder(
            builder: (context) => wallpaperSurfaceText(
              context,
              const Text('实色卡片'),
              onWallpaper: false,
            ),
          ),
          const Text('状态', style: TextStyle(color: Colors.green)),
        ],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        builder: (_, child) =>
            WallpaperSampleSurface(palette: palette, child: child!),
        home: page('设置'),
      ),
    );
    Color? inheritedInk(String label) =>
        DefaultTextStyle.of(tester.element(find.text(label))).style.color;
    expect(inheritedInk('设置'), palette.strong);
    navigator.currentState!.push<void>(
      MaterialPageRoute(builder: (_) => page('数据大盘')),
    );
    await tester.pumpAndSettle();
    expect(inheritedInk('数据大盘'), palette.strong);
    expect(inheritedInk('实色卡片'), isNot(palette.strong));
    expect(tester.widget<Text>(find.text('状态')).style!.color, Colors.green);
  });

  testWidgets('a shared island does not add a white contrast veil', (
    tester,
  ) async {
    final theme = TideTheme();
    addTearDown(theme.dispose);
    const label = Text('浮岛标题', style: TextStyle(color: darkInk));
    final island = find.byType(TideGlassIsland);
    Future<Color> render(bool wallpaper) async {
      await tester.pumpWidget(
        SkyTideThemeProvider(
          theme: theme,
          child: MaterialApp(
            home: LocalWallpaperReadability(
              active: wallpaper,
              child: const Center(child: TideGlassIsland(child: label)),
            ),
          ),
        ),
      );
      final boxes = find.descendant(
        of: island,
        matching: find.byType(Container),
      );
      return (tester.widget<Container>(boxes.first).decoration!
              as BoxDecoration)
          .color!;
    }

    final normal = await render(false);
    final originalLabel = tester.element(find.text('浮岛标题'));
    final protected = await render(true);
    expect(protected, normal);
    expect(protected.a, lessThan(1));
    expect(tester.element(find.text('浮岛标题')), same(originalLabel));
    expect(tester.widget<Text>(find.text('浮岛标题')).style!.color, darkInk);
  });
}
