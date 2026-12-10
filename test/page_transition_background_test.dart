import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_liquid_glass.dart';
import 'package:skytide/tide_live_glass.dart';
import 'package:skytide/wallpaper_readability.dart';

class _WallpaperGlassTheme extends TideTheme {
  @override
  bool get hasGlobalBackground => true;

  @override
  bool get isGlobalBackgroundReady => true;

  @override
  ImageProvider<Object> get globalBackgroundImage =>
      const AssetImage('assets/images/logo.png');
}

class _DarkWallpaperGlassTheme extends _WallpaperGlassTheme {
  static const wallpaper = Color(0xFF125C52);
  static final _image = MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGMQigkCAAFEAMEUAEIBAAAAAElFTkSuQmCC',
    ),
  );

  @override
  ImageProvider<Object> get globalBackgroundImage => _image;

  @override
  double get effectiveBackgroundOpacity => 0;

  @override
  final wallpaperPalette = WallpaperPalette(
    samples: const [wallpaper],
    scrim: Colors.transparent,
    background: Colors.white,
    primary: Colors.white,
    secondary: Colors.white,
  );
}

void main() {
  testWidgets(
    'predictive back keeps outgoing wallpaper and its card from flashing',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      final capture = GlobalKey();
      final theme = _DarkWallpaperGlassTheme();
      addTearDown(theme.dispose);
      const outgoing = ValueKey('outgoing-wallpaper');
      const card = ValueKey('outgoing-glass-card');
      // A vivid preceding page makes any unintended transparency obvious.
      await tester.pumpWidget(
        SkyTideThemeProvider(
          theme: theme,
          child: MaterialApp(
            navigatorKey: navigator,
            theme: ThemeData(
              platform: TargetPlatform.android,
              pageTransitionsTheme: tidePageTransitionsTheme,
            ),
            builder: (_, child) => RepaintBoundary(
              key: capture,
              child: TideBackground(child: child!),
            ),
            home: const Scaffold(backgroundColor: Color(0xFFFF00FF)),
          ),
        ),
      );
      await tester.runAsync(
        () =>
            precacheImage(theme.globalBackgroundImage, capture.currentContext!),
      );
      await tester.pumpAndSettle();
      navigator.currentState!.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => const TideBackground(
            key: outgoing,
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: Center(
                child: SizedBox(
                  width: 180,
                  height: 100,
                  child: TideLiquidGlass.base(
                    key: card,
                    child: SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<Color> sample(Offset point) async =>
          (await tester.runAsync(() async {
            final boundary =
                capture.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await boundary.toImage(pixelRatio: 1);
            try {
              final bytes = (await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              ))!;
              final offset =
                  (point.dy.round() * image.width + point.dx.round()) * 4;
              return Color.fromARGB(
                bytes.getUint8(offset + 3),
                bytes.getUint8(offset),
                bytes.getUint8(offset + 1),
                bytes.getUint8(offset + 2),
              );
            } finally {
              image.dispose();
            }
          }))!;

      final page = find.byKey(outgoing);
      final lens = find.descendant(
        of: find.byKey(card),
        matching: find.byType(TideLiveGlass),
      );
      final lensState = tester.state(lens);
      expect(
        tester.widget<TideLiveGlass>(lens).settings.platformViewFallbackColor,
        _DarkWallpaperGlassTheme.wallpaper,
      );
      final rest = tester.getRect(page);
      Offset wallpaperPoint(Rect rect) =>
          Offset(rect.left + rect.width / 4, rect.center.dy);
      final baseline = await sample(wallpaperPoint(rest));
      final cardBaseline = await sample(tester.getCenter(lens));
      Future<Object?> gesture(String method, [Object? args]) async {
        const channel = SystemChannels.backGesture;
        Object? result;
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(method, args)),
          (reply) => result = channel.codec.decodeEnvelope(reply!),
        );
        return result;
      }

      expect(
        await gesture('startBackGesture', {
          'touchOffset': [5.0, 300.0],
          'progress': 0.0,
          'swipeEdge': 0,
        }),
        isTrue,
      );
      void expectNear(Color actual, Color expected) {
        // Native predictive back intentionally dims slightly. The old shared
        // backdrop exposed magenta; an unbacked white lens is also far off.
        expect(actual.r, closeTo(expected.r, .15));
        expect(actual.g, closeTo(expected.g, .15));
        expect(actual.b, closeTo(expected.b, .15));
      }

      for (final progress in [.2, .4, .55, .75]) {
        await gesture('updateBackGestureProgress', {
          'touchOffset': [progress * 360, 300.0],
          'progress': progress,
          'swipeEdge': 0,
        });
        await tester.pump();
        final moved = tester.getRect(page);
        expect(moved, isNot(rest));
        expect(tester.state(lens), same(lensState));
        expectNear(await sample(wallpaperPoint(moved)), baseline);
        expectNear(await sample(tester.getCenter(lens)), cardBaseline);
      }
      await gesture('cancelBackGesture');
      await tester.pumpAndSettle();
      expect(tester.getRect(page), rest);
      expect(await sample(wallpaperPoint(rest)), baseline);
      expectNear(await sample(tester.getCenter(lens)), cardBaseline);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  for (final platform in [
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.windows,
  ]) {
    testWidgets(
      'wallpaper glass uses the original page transition: $platform',
      (tester) async {
        final navigator = GlobalKey<NavigatorState>();
        final theme = _WallpaperGlassTheme();
        addTearDown(theme.dispose);
        const spaceGlass = ValueKey('space glass');
        const detailGlass = ValueKey('detail glass');
        Widget page(Key key) => TideBackground(
          key: ValueKey('wallpaper-${key.toString()}'),
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: Center(
              child: SizedBox(
                width: 150,
                height: 80,
                child: TideLiquidGlass.base(
                  key: key,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpWidget(
          SkyTideThemeProvider(
            theme: theme,
            child: MaterialApp(
              navigatorKey: navigator,
              theme: ThemeData(
                platform: platform,
                pageTransitionsTheme: tidePageTransitionsTheme,
              ),
              builder: (_, child) => TideBackground(child: child!),
              home: page(spaceGlass),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Finder lens(Key key) => find.descendant(
          of: find.byKey(key),
          matching: find.byType(TideLiveGlass),
        );
        void expectLive(Key key, State state) {
          final glass = lens(key);
          expect(tester.state(glass), same(state));
        }

        final originalState = tester.state(lens(spaceGlass));
        final originalPosition = tester.getCenter(lens(spaceGlass));
        // Use default allowSnapshotting, just like the World Book entry.
        navigator.currentState!.push<void>(
          MaterialPageRoute<void>(builder: (_) => page(detailGlass)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        final detailState = tester.state(lens(detailGlass));
        expectLive(spaceGlass, originalState);
        expectLive(detailGlass, detailState);
        void expectOwnWallpaper(Key key) {
          final background = find.byKey(
            ValueKey('wallpaper-${key.toString()}'),
          );
          expect(
            find.descendant(of: background, matching: find.byType(Image)),
            findsOneWidget,
          );
        }

        expectOwnWallpaper(spaceGlass);
        expectOwnWallpaper(detailGlass);
        final context = tester.element(lens(detailGlass));
        expect(
          Theme.of(context).pageTransitionsTheme,
          tidePageTransitionsTheme,
        );
        await tester.pumpAndSettle();
        expectLive(detailGlass, detailState);
        navigator.currentState!.pop();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expectLive(spaceGlass, originalState);
        expectLive(detailGlass, detailState);
        expectOwnWallpaper(detailGlass);
        await tester.pumpAndSettle();
        expectLive(spaceGlass, originalState);
        expect(tester.getCenter(lens(spaceGlass)), originalPosition);
      },
    );
  }

  for (final brightness in Brightness.values) {
    for (final hasBackground in [false, true]) {
      testWidgets(
        'push and pop preserve background: $brightness, image=$hasBackground',
        (tester) async {
          final navigator = GlobalKey<NavigatorState>();
          final capture = GlobalKey();
          final background = hasBackground
              ? const Color(0xFF287A6F)
              : brightness == Brightness.dark
              ? const Color(0xFF151820)
              : const Color(0xFFF3F5FA);
          // Deliberately different from the page background: the default
          // Material transition exposes this surface during push and pop.
          const surface = Color(0xFFFF00FF);
          Widget page() => ColoredBox(
            color: hasBackground ? Colors.transparent : background,
            child: const Scaffold(backgroundColor: Colors.transparent),
          );
          await tester.pumpWidget(
            MaterialApp(
              navigatorKey: navigator,
              theme: ThemeData(
                platform: TargetPlatform.android,
                brightness: brightness,
                colorScheme: ColorScheme.fromSeed(
                  seedColor: Colors.purple,
                  brightness: brightness,
                ).copyWith(surface: surface),
                pageTransitionsTheme: tidePageTransitionsTheme,
              ),
              builder: (_, child) => RepaintBoundary(
                key: capture,
                child: ColoredBox(color: background, child: child!),
              ),
              home: page(),
            ),
          );
          await tester.pumpAndSettle();

          Future<void> expectBackground() async {
            final pixel = await tester.runAsync(() async {
              final boundary =
                  capture.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary;
              final image = await boundary.toImage(pixelRatio: 1);
              try {
                final bytes = (await image.toByteData(
                  format: ui.ImageByteFormat.rawRgba,
                ))!;
                final offset =
                    ((image.height ~/ 2) * image.width + image.width ~/ 2) * 4;
                return Color.fromARGB(
                  bytes.getUint8(offset + 3),
                  bytes.getUint8(offset),
                  bytes.getUint8(offset + 1),
                  bytes.getUint8(offset + 2),
                );
              } finally {
                image.dispose();
              }
            });
            expect(pixel, background);
          }

          await expectBackground();
          navigator.currentState!.push<void>(
            MaterialPageRoute(builder: (_) => page()),
          );
          await tester.pump();
          for (var frame = 0; frame < 6; frame++) {
            await tester.pump(const Duration(milliseconds: 50));
            await expectBackground();
          }
          await tester.pumpAndSettle();
          navigator.currentState!.pop();
          await tester.pump();
          for (var frame = 0; frame < 6; frame++) {
            await tester.pump(const Duration(milliseconds: 50));
            await expectBackground();
          }
          await tester.pumpAndSettle();
          await expectBackground();
        },
      );
    }
  }
}
