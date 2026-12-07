import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_liquid_glass.dart';
import 'package:skytide/tide_live_glass.dart';
import 'package:skytide/tide_transition_backdrop.dart';

class _WallpaperGlassTheme extends TideTheme {
  @override
  bool get hasGlobalBackground => true;

  @override
  bool get isGlobalBackgroundReady => true;

  @override
  ImageProvider<Object> get globalBackgroundImage =>
      const AssetImage('assets/images/logo.png');
}

void main() {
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
              builder: (_, child) =>
                  TideBackground(providesGlobalBackdrop: true, child: child!),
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
        expect(
          find.byType(TideTransitionBackdrop),
          platform == TargetPlatform.android ? findsNWidgets(2) : findsNothing,
        );
        if (platform == TargetPlatform.android) {
          expect(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Image &&
                  widget.key != TideTransitionBackdrop.imageKey,
            ),
            findsOneWidget, // the shared wallpaper, not one per moving page
          );
        }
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
