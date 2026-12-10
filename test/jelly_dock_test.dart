import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  const indicatorKey = ValueKey('jelly-dock-indicator');
  const buttonsKey = ValueKey('jelly-dock-buttons');
  final lens = find.byWidgetPredicate(
    (widget) =>
        widget is TideLiquidGlass && widget.preset == TideGlassPreset.dockLens,
  );
  final livePill = find.descendant(
    of: lens,
    matching: find.byType(TideLiveGlass),
  );

  for (final (hasWallpaper, wallpaperGlass) in [
    (false, true),
    (true, true),
    (true, false),
  ]) {
    testWidgets(
      'dock lens follows drag (wallpaper: $hasWallpaper, glass: $wallpaperGlass)',
      (tester) async {
        const hapticsChannel = MethodChannel('skytide.native.channel');
        final vibrationDurations = <int>[];
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(hapticsChannel, (call) async {
          if (call.method != 'vibrate') return null;
          vibrationDurations.add(call.arguments['duration'] as int);
          return true;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(hapticsChannel, null),
        );
        final theme = TideTheme()
          ..configureBackgroundPreview(
            TideTheme(),
            path: hasWallpaper ? 'wallpaper.png' : '',
            opacity: .42,
            enableLiquidGlass: wallpaperGlass,
          );
        final selections = <int>[];
        await _mount(tester, selections, theme: theme);
        expect(theme.hasGlobalBackground, hasWallpaper);
        expect(theme.useLiquidGlass, hasWallpaper && wallpaperGlass);
        List<Key?> paintOrder() => tester
            .widget<Stack>(
              find
                  .ancestor(
                    of: find.byKey(indicatorKey),
                    matching: find.byType(Stack),
                  )
                  .first,
            )
            .children
            .map((child) => child.key)
            .toList();
        expect(
          find.descendant(
            of: find.byWidgetPredicate(
              (widget) =>
                  widget is TideLiquidGlass &&
                  widget.preset == TideGlassPreset.dock,
            ),
            matching: find.byType(TideLiveGlass),
          ),
          findsOneWidget,
        );
        expect(livePill, findsNothing);
        expect(paintOrder(), [indicatorKey, buttonsKey]);

        final restingRect = tester.getRect(pill);
        final start = tester.getCenter(_tab(0));
        expect(restingRect.center.dy, closeTo(start.dy, .01));
        final snap = tester.getCenter(_tab(2));
        final step = snap.dx - tester.getCenter(_tab(1)).dx;
        final insideSlot = Offset(snap.dx - step * .35, start.dy - 30);
        final gesture = await tester.startGesture(start);
        await tester.pump(const Duration(milliseconds: 99));
        expect(livePill, findsNothing);
        expect(vibrationDurations, isEmpty);
        await tester.pump(const Duration(milliseconds: 1));
        expect(livePill, findsOneWidget);
        await tester.pump(const Duration(milliseconds: 32));
        expect(tester.getRect(pill).height, greaterThan(restingRect.height));
        await tester.pump(const Duration(milliseconds: 78));
        final raisedRect = tester.getRect(pill);
        expect(raisedRect.center.dy, closeTo(start.dy, .01));
        expect(raisedRect.height, greaterThan(restingRect.height + 4));
        expect(raisedRect.width, greaterThan(restingRect.width));
        expect(livePill, findsOneWidget);
        final settings = tester.widget<TideLiveGlass>(livePill).settings;
        expect(settings.refractiveIndex, greaterThan(1.4));
        expect(settings.glassColor.a, lessThan(.06));
        expect(settings.backerColor?.a, lessThan(.06));
        expect(tester.widget<Container>(pill).decoration, isNull);
        final rim =
            tester.widget<Container>(pill).foregroundDecoration
                as BoxDecoration;
        expect((rim.border! as Border).top.color.a, greaterThan(.1));
        expect(rim.color, isNull);
        expect(paintOrder(), [buttonsKey, indicatorKey]);
        expect(vibrationDurations, [38]);
        Color? iconColor(int tab) => tester
            .widget<Icon>(
              find.descendant(of: _tab(tab), matching: find.byType(Icon)),
            )
            .color;

        await gesture.moveTo(tester.getCenter(_tab(1)));
        await tester.pump();
        await gesture.moveTo(insideSlot);
        await tester.pump();
        final stretched = tester.getRect(pill);
        expect(stretched.width, greaterThan(raisedRect.width + 4));
        expect(stretched.height, lessThan(raisedRect.height));
        await tester.pump(const Duration(milliseconds: 125));
        expect(tester.getRect(pill).width, lessThan(raisedRect.width));
        await tester.pump(const Duration(milliseconds: 175));
        expect(tester.getRect(pill).width, closeTo(raisedRect.width, .01));
        expect(tester.getCenter(pill).dx, closeTo(insideSlot.dx, .01));
        expect(tester.getCenter(pill).dy, closeTo(start.dy, .01));
        expect(selections, isEmpty);
        expect(iconColor(0), theme.primary);
        expect(iconColor(1), isNot(theme.primary));
        expect(iconColor(2), isNot(theme.primary));
        expect(vibrationDurations, [38]);
        await gesture.up();
        await tester.pump();
        expect(tester.getCenter(pill).dx, closeTo(insideSlot.dx, .01));
        expect(livePill, findsNothing);
        expect(paintOrder(), [indicatorKey, buttonsKey]);
        expect(selections, [2]);
        expect(iconColor(0), isNot(theme.primary));
        expect(iconColor(2), theme.primary);
        expect(vibrationDurations, [38, 16]);
        await tester.pump(const Duration(milliseconds: 215));
        expect(tester.getCenter(pill).dx, greaterThan(snap.dx));
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.getCenter(pill).dx, closeTo(snap.dx, .01));
        expect(tester.getCenter(pill).dy, closeTo(start.dy, .01));
        expect(tester.getRect(pill).height, closeTo(restingRect.height, .01));
      },
    );
  }

  testWidgets('a quick tap switches once without lifting the capsule', (
    tester,
  ) async {
    final selections = <int>[];
    await _mount(tester, selections, theme: TideTheme());
    final gesture = await tester.startGesture(tester.getCenter(_tab(2)));
    await tester.pump(const Duration(milliseconds: 70));
    expect(selections, isEmpty);
    expect(lens, findsNothing);
    await gesture.up();
    await tester.pump();
    expect(selections, [2]);
    expect(lens, findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
    expect(selections, [2]);
    expect(lens, findsNothing);
  });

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
      await tester.pump(const Duration(milliseconds: 100));
      await gesture.moveTo(last - const Offset(50, 0));
      await tester.pump();
      expect(livePill, findsOneWidget);
      expect(tester.getCenter(pill).dx, closeTo(last.dx, .01));
      await gesture.cancel();
      await tester.pump();
      expect(selections, isEmpty);
      expect(tester.getCenter(pill).dx, closeTo(start.dx, .01));

      final second = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 100));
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
