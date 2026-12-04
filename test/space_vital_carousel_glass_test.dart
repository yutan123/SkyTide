import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/bot_data_page.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_live_glass.dart';

class _WallpaperTheme extends TideTheme {
  @override
  bool get hasGlobalBackground => true;
}

void main() {
  testWidgets('the same live glass stays mounted throughout metric changes', (
    tester,
  ) async {
    final theme = _WallpaperTheme();
    addTearDown(theme.dispose);
    final index = ValueNotifier(0);
    addTearDown(index.dispose);
    var taps = 0;

    await tester.pumpWidget(
      SkyTideThemeProvider(
        theme: theme,
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox.square(
                dimension: 200,
                child: ValueListenableBuilder(
                  valueListenable: index,
                  builder: (_, metric, _) => VitalMetricCard(
                    liquid: true,
                    data: const {},
                    index: metric,
                    transitionId: ('bot', metric),
                    onTap: () => taps++,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final glass = find.byType(TideLiveGlass);
    final card = find.byType(VitalMetricCard);
    final initialGlass = tester.element(glass);
    final initialBounds = tester.getRect(glass);
    final opacity = find.ancestor(
      of: glass,
      matching: find.byType(FadeTransition),
    );
    final contentFade = find.descendant(
      of: card,
      matching: find.byType(FadeTransition),
    );
    final outerFades = opacity.evaluate().length;

    index.value = 1;
    await tester.pump();
    for (final ms in [30, 100, 100, 221]) {
      await tester.pump(Duration(milliseconds: ms));
      expect(tester.element(glass), same(initialGlass));
      expect(tester.getRect(glass), initialBounds);
      expect(opacity, findsNWidgets(outerFades));
      expect(contentFade, ms == 221 ? findsOneWidget : findsNWidgets(2));
    }
    expect(find.text(vitalTitles[0]), findsNothing);
    expect(find.text(vitalTitles[1]), findsOneWidget);
    await tester.tap(card);
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });
}
