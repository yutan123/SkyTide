import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/main.dart' show JellyDock;
import 'package:skytide/theme.dart';
import 'package:skytide/tide_liquid_glass.dart';
import 'package:skytide/tide_live_glass.dart';

const _pillKey = ValueKey('jelly-dock-capsule');
Finder _tab(int i) => find.byKey(ValueKey('jelly-dock-tab-$i'));

Future<void> _mount(
  WidgetTester tester,
  List<int> selections, {
  required TideTheme theme,
  TextDirection direction = TextDirection.ltr,
  bool reduceMotion = false,
}) async {
  addTearDown(theme.dispose);
  var selected = 0;
  await tester.pumpWidget(
    SkyTideThemeProvider(
      theme: theme,
      child: MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(disableAnimations: reduceMotion),
            child: Directionality(
              textDirection: direction,
              child: Center(
                child: SizedBox(
                  width: 400,
                  child: StatefulBuilder(
                    builder: (_, setState) => JellyDock(
                      currentIndex: selected,
                      onTap: (index) {
                        selections.add(index);
                        setState(() => selected = index);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  final pill = find.byKey(_pillKey);
  final livePill = find.descendant(
    of: pill,
    matching: find.byType(TideLiveGlass),
  );

  for (final hasWallpaper in [false, true]) {
    testWidgets(
      'dock lens follows drag and rebounds (wallpaper: $hasWallpaper)',
      (tester) async {
        final theme = TideTheme()
          ..configureBackgroundPreview(
            TideTheme(),
            path: hasWallpaper ? 'wallpaper.png' : '',
            opacity: .42,
            enableLiquidGlass: true,
          );
        final selections = <int>[];
        await _mount(tester, selections, theme: theme);
        expect(theme.hasGlobalBackground, hasWallpaper);
        expect(livePill, hasWallpaper ? findsOneWidget : findsNothing);

        final restingY = tester.getCenter(pill).dy;
        final start = tester.getCenter(_tab(0));
        final snap = tester.getCenter(_tab(2));
        final step = snap.dx - tester.getCenter(_tab(1)).dx;
        final insideSlot = Offset(snap.dx - step * .35, start.dy - 30);
        final gesture = await tester.startGesture(start);
        await tester.pump(const Duration(milliseconds: 520));
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.getCenter(pill).dy, lessThan(restingY - 5));
        expect(livePill, findsOneWidget);
        final glass = tester.widget<TideLiquidGlass>(
          find.descendant(of: pill, matching: find.byType(TideLiquidGlass)),
        );
        expect(glass.preset, TideGlassPreset.accentCapsule);

        await gesture.moveTo(insideSlot);
        await tester.pump();
        expect(tester.getCenter(pill).dx, closeTo(insideSlot.dx, .01));
        expect(selections, isEmpty);
        await gesture.up();
        await tester.pump();
        expect(tester.getCenter(pill).dx, closeTo(insideSlot.dx, .01));
        expect(selections, [2]);
        await tester.pump(const Duration(milliseconds: 215));
        expect(tester.getCenter(pill).dx, greaterThan(snap.dx));
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.getCenter(pill).dx, closeTo(snap.dx, .01));
        expect(tester.getCenter(pill).dy, closeTo(restingY, .01));
        expect(livePill, hasWallpaper ? findsOneWidget : findsNothing);
      },
    );
  }

  testWidgets(
    'cancel restores the tab, and RTL still snaps and taps normally',
    (tester) async {
      final selections = <int>[];
      final theme = TideTheme()
        ..configureBackgroundPreview(
          TideTheme(),
          path: '',
          opacity: .42,
          enableLiquidGlass: false,
        );
      await _mount(
        tester,
        selections,
        theme: theme,
        direction: TextDirection.rtl,
        reduceMotion: true,
      );
      final start = tester.getCenter(_tab(0));
      final last = tester.getCenter(_tab(3));
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 520));
      await gesture.moveTo(last - const Offset(50, 0));
      await tester.pump();
      expect(livePill, findsNothing);
      expect(tester.getCenter(pill).dx, closeTo(last.dx, .01));
      await gesture.cancel();
      await tester.pump();
      expect(selections, isEmpty);
      expect(tester.getCenter(pill).dx, closeTo(start.dx, .01));

      final second = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 520));
      await second.moveTo(last);
      await second.up();
      await tester.pump();
      expect(selections, [3]);
      expect(tester.getCenter(pill).dx, closeTo(last.dx, .01));
      await tester.tap(_tab(1));
      await tester.pump();
      expect(selections, [3, 1]);
    },
  );
}
