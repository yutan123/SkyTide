import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_live_glass.dart';
import 'package:skytide/tide_popover.dart';

class _PopoverTheme extends TideTheme {
  _PopoverTheme({required this.liquidEnabled, required this.dark});

  final bool liquidEnabled;
  final bool dark;

  @override
  bool get hasGlobalBackground => true;

  @override
  bool get enableLiquidGlass => liquidEnabled;

  @override
  bool get isDark => dark;
}

void main() {
  for (final (glass, dark) in [(false, false), (true, false), (true, true)]) {
    testWidgets('anchored menu material: glass=$glass dark=$dark', (
      tester,
    ) async {
      final theme = _PopoverTheme(liquidEnabled: glass, dark: dark);
      addTearDown(theme.dispose);
      String? result;
      await tester.pumpWidget(
        SkyTideThemeProvider(
          theme: theme,
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: TidePopoverAnchor(
                  builder: (anchor) => TextButton(
                    onPressed: () async {
                      result = await showTidePopover<String>(
                        context: anchor,
                        builder: (_) => const TidePopoverItem(
                          icon: Icons.photo,
                          label: '照片',
                          value: 'photo',
                        ),
                      );
                    },
                    child: const Text('打开'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      final blur = find.byType(BackdropFilter);
      if (glass) {
        expect(blur, findsOneWidget);
        expect(
          find.ancestor(of: blur, matching: find.byType(Opacity)),
          findsNothing,
        );
        expect(find.byType(TideLiveGlass), findsNothing);
        final radius = tester
            .widget<ClipRRect>(
              find.ancestor(of: blur, matching: find.byType(ClipRRect)).first,
            )
            .borderRadius;
        expect(radius, BorderRadius.circular(24));
        await tester.pumpAndSettle();
        final fill = tester.widget<DecoratedBox>(
          find.descendant(of: blur, matching: find.byType(DecoratedBox)),
        );
        final gradient = (fill.decoration as BoxDecoration).gradient!;
        expect(gradient.colors.first.a, inExclusiveRange(.5, .9));
        expect(
          gradient.colors.first.computeLuminance(),
          dark ? lessThan(.1) : greaterThan(.9),
        );
      } else {
        expect(blur, findsNothing);
        final panel = tester.widget<Material>(
          find
              .ancestor(of: find.text('照片'), matching: find.byType(Material))
              .first,
        );
        expect(panel.color, theme.surface);
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('照片'));
      await tester.pumpAndSettle();
      expect(result, 'photo');
      expect(blur, findsNothing);
    });
  }
}
