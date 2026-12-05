import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/chat_header_color.dart';
import 'package:skytide/chat_look_widgets.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_glass_island.dart';
import 'package:skytide/wallpaper_readability.dart';

void main() {
  const darkInk = Color(0xFF1C1C1E);
  const lightInk = Color(0xFFECEDF0);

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

  testWidgets('wallpaper halo preserves the existing text role and label', (
    tester,
  ) async {
    const style = TextStyle(color: darkInk, fontSize: 17);
    final protected = const TextTheme(
      bodyMedium: style,
    ).withWallpaperHalo(darkInk).bodyMedium!;
    expect(protected.color, style.color);
    expect(protected.fontSize, style.fontSize);
    expect(protected.shadows, hasLength(1));
    await tester.pumpWidget(
      MaterialApp(
        home: DefaultTextStyle(
          style: protected,
          child: const Text('同一句话保持同一个颜色'),
        ),
      ),
    );
    expect(find.text('同一句话保持同一个颜色'), findsOneWidget);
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

  testWidgets('a shared island protects text without replacing its subtree', (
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
    expect(protected.a, greaterThan(normal.a));
    expect(protected.a, lessThan(1));
    expect(tester.element(find.text('浮岛标题')), same(originalLabel));
    expect(tester.widget<Text>(find.text('浮岛标题')).style!.color, darkInk);
  });
}
