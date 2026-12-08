import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_liquid_glass.dart';
import 'package:skytide/tide_live_glass.dart';
import 'package:skytide/tide_transition_backdrop.dart';

class _WallpaperTheme extends TideTheme {
  @override
  bool get hasGlobalBackground => true;
}

void main() {
  testWidgets('wallpaper glass keeps scroll events at both Android edges', (
    tester,
  ) async {
    final theme = _WallpaperTheme();
    addTearDown(theme.dispose);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final events = <double>[];
    Widget app(bool glass) => SkyTideThemeProvider(
      theme: theme,
      child: MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android, useMaterial3: true),
        scrollBehavior: TideScrollBehavior(wallpaperGlass: glass),
        home: Scaffold(
          body: NotificationListener<OverscrollNotification>(
            onNotification: (event) {
              events.add(event.overscroll);
              return false;
            },
            child: SingleChildScrollView(
              controller: controller,
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TideLiquidGlass.base(child: SizedBox(height: 100)),
                  SizedBox(height: 900),
                  TideLiquidGlass.base(child: SizedBox(height: 100)),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(app(false));
    final stretch = find.byType(StretchingOverscrollIndicator);
    expect(stretch, findsOneWidget);
    await tester.pumpWidget(app(true));
    expect(stretch, findsNothing);
    expect(controller.position.physics, isA<ClampingScrollPhysics>());

    for (final bottom in [false, true]) {
      controller.jumpTo(bottom ? controller.position.maxScrollExtent : 0);
      await tester.pump();
      final glass = find.byType(TideLiveGlass).at(bottom ? 1 : 0);
      final state = tester.state(glass);
      final drag = await tester.startGesture(
        tester.getCenter(find.byType(SingleChildScrollView)),
      );
      for (var i = 0; i < 3; i++) {
        await drag.moveBy(Offset(0, bottom ? -60 : 60));
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.state(glass), same(state));
        expect(stretch, findsNothing);
      }
      expect(events.any((delta) => bottom ? delta > 0 : delta < 0), isTrue);
      await drag.up();
      await tester.pumpAndSettle();
      expect(tester.state(glass), same(state));
    }
  });
}
