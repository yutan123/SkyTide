import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/chat_look.dart';
import 'package:skytide/chat_look_widgets.dart';
import 'package:skytide/data_dashboard.dart';
import 'package:skytide/db.dart';
import 'package:skytide/global_background_page.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/tide_appearance_surface.dart';
import 'package:skytide/tide_glass_tuning.dart';
import 'package:skytide/tide_live_glass.dart';
import 'package:skytide/ui_components.dart';
import 'package:skytide/ui_profile.dart';
import 'package:skytide/ui_space_square.dart';

import 'support/sqlite_bridge.dart';

void main() {
  test('damaged and out of range settings recover safely', () {
    expect(
      TideGlassTuning.decode('[').encode(),
      TideGlassTuning.defaults.encode(),
    );
    final tuning = TideGlassTuning.decode(
      '{"blur":99,"thickness":0,"refraction":-3,"highlight":"invalid"}',
    );
    expect(
      [tuning.blur, tuning.thickness, tuning.refraction, tuning.highlight],
      [5, .4, 0, 1],
    );
    expect(TideGlassTuning.decode(tuning.encode()).encode(), tuning.encode());
  });

  testWidgets('startup restores tuning persisted with wallpaper settings', (
    tester,
  ) async {
    final db = SqliteBridge();
    await tester.runAsync(() async {
      await db.open();
      try {
        final theme = TideTheme();
        final restored = TideTheme();
        addTearDown(theme.dispose);
        addTearDown(restored.dispose);
        await tester.pumpWidget(const MaterialApp(home: SizedBox()));
        final tuning = TideGlassTuning.defaults.copyWith(
          blur: 3,
          highlight: .6,
        );
        await theme.setGlobalBackground(
          '',
          context: tester.element(find.byType(SizedBox).first),
          glassTuning: tuning,
          enableLiquidGlass: false,
        );
        await restored.loadFromDB();
        expect(restored.glassTuning.encode(), tuning.encode());
        expect(restored.enableLiquidGlass, isFalse);
        await restored.restoreDefaults();
        await theme.loadFromDB();
        expect(theme.glassTuning.encode(), TideGlassTuning.defaults.encode());
      } finally {
        await db.close();
      }
    });
  });

  testWidgets(
    'framed Space and General Settings previews share draft wallpaper tuning',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final dir = Directory.systemTemp.createTempSync('skytide-glass-tuning');
      addTearDown(() => dir.deleteSync(recursive: true));
      final wallpaper = File('${dir.path}/wallpaper.png')
        ..writeAsBytesSync(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
          ),
        );
      final theme = TideTheme();
      addTearDown(theme.dispose);
      theme.configureBackgroundPreview(
        theme,
        path: wallpaper.path,
        opacity: .38,
        enableLiquidGlass: true,
      );
      await tester.pumpWidget(
        SkyTideThemeProvider(
          theme: theme,
          child: const MaterialApp(home: GlobalBackgroundPage()),
        ),
      );
      final lenses = find.descendant(
        of: find.byType(SpacePage),
        matching: find.byType(TideLiveGlass),
      );
      final settings = find.byType(GeneralSettingsPage);
      final settingsLenses = find.descendant(
        of: settings,
        matching: find.byType(TideLiveGlass),
      );
      expect(tester.widget<GeneralSettingsPage>(settings).previewOnly, isTrue);
      expect(find.widgetWithText(SwitchListTile, '今日一言生成'), findsOneWidget);
      expect(
        find.widgetWithText(SwitchListTile, '今日一言生成').hitTestable(),
        findsNothing,
      );
      Finder frame(String name) => find.descendant(
        of: find.byKey(ValueKey('wallpaper-$name-preview')),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.position == DecorationPosition.foreground &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).border != null,
        ),
      );
      final leftFrame = tester.getRect(frame('space'));
      final rightFrame = tester.getRect(frame('settings'));
      for (final name in ['space', 'settings']) {
        final decoration =
            tester.widget<DecoratedBox>(frame(name)).decoration
                as BoxDecoration;
        final side = (decoration.border! as Border).top;
        expect(side.width, 3);
        expect(side.color.a, 1);
        expect(side.color.computeLuminance(), lessThan(.04));
      }
      expect(leftFrame.right, lessThan(rightFrame.left));
      expect(leftFrame.width, closeTo(rightFrame.width, .01));
      expect(leftFrame.height, closeTo(rightFrame.height, .01));
      expect(lenses, findsAtLeastNWidgets(3));
      expect(settingsLenses, findsAtLeastNWidgets(3));
      final original = tester.widget<TideLiveGlass>(lenses.first).settings;
      final originalSettings = tester
          .widget<TideLiveGlass>(settingsLenses.first)
          .settings;
      final glassState = tester.state(lenses.first);
      final sliders = find.byType(Slider);
      for (final (index, value) in [(1, 3.0), (2, 1.6), (3, .5), (4, .25)]) {
        tester.widget<Slider>(sliders.at(index)).onChanged!(value);
        await tester.pump();
      }
      final adjusted = tester.widget<TideLiveGlass>(lenses.first).settings;
      final adjustedSettings = tester
          .widget<TideLiveGlass>(settingsLenses.first)
          .settings;
      expect(adjusted.blur, closeTo(original.blur * 3, .001));
      expect(adjustedSettings.blur, closeTo(originalSettings.blur * 3, .001));
      expect(adjusted.thickness, closeTo(original.thickness * 1.6, .001));
      expect(
        adjusted.refractiveIndex,
        closeTo(1 + (original.refractiveIndex - 1) * .5, .001),
      );
      expect(
        adjusted.fresnelStrength,
        closeTo(original.fresnelStrength * .25, .001),
      );
      expect(tester.state(lenses.first), same(glassState));
      expect(theme.glassTuning, same(TideGlassTuning.defaults));
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, '恢复默认'))
          .onPressed!();
      await tester.pump();
      expect(tester.widget<TideLiveGlass>(lenses.first).settings, original);
      tester
          .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, '启用液态玻璃'))
          .onChanged!(false);
      await tester.pump();
      expect(lenses, findsNothing);
      expect(settingsLenses, findsNothing);
      expect(sliders, findsOneWidget);
      expect(theme.enableLiquidGlass, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('inherited chat cards use glass but explicit solid wins', (
    tester,
  ) async {
    final source = TideTheme();
    final preview = TideTheme();
    addTearDown(source.dispose);
    addTearDown(preview.dispose);
    source.configureBackgroundPreview(
      source,
      path: 'fixture.png',
      opacity: .38,
      enableLiquidGlass: true,
    );
    Future<void> show(ChatLook look) async {
      preview.configureChatLookPreview(source, look);
      await tester.pumpWidget(
        SkyTideThemeProvider(
          theme: preview,
          revision: look,
          child: const MaterialApp(
            home: Scaffold(
              body: Center(
                child: ChatLookCard(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.all(Radius.circular(16)),
                  ),
                  child: Text('Card'),
                ),
              ),
            ),
          ),
        ),
      );
    }

    await show(ChatLook.defaults);
    expect(find.byType(TideLiveGlass), findsOneWidget);
    await show(
      ChatLook.defaults.withMaterial(ChatLookPart.card, ChatLookMaterial.solid),
    );
    expect(find.byType(TideLiveGlass), findsNothing);
  });

  testWidgets('glass cards do not paint a contrast veil above the lens', (
    tester,
  ) async {
    final theme = TideTheme();
    addTearDown(theme.dispose);
    theme.configureBackgroundPreview(
      theme,
      path: 'fixture.png',
      opacity: .38,
      enableLiquidGlass: true,
    );

    await tester.pumpWidget(
      SkyTideThemeProvider(
        theme: theme,
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const FrostCard(child: Text('Frost')),
                const GlassCard(child: Text('Glass')),
                const TideMaterialCard(child: Text('Material')),
                TideDecoratedCard(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Text('Decorated'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final lenses = find.byType(TideLiveGlass);
    expect(lenses, findsNWidgets(4));
    for (final type in [
      FrostCard,
      GlassCard,
      TideMaterialCard,
      TideDecoratedCard,
    ]) {
      final card = find.byType(type);
      final decorations = tester.widgetList<DecoratedBox>(
        find.descendant(of: card, matching: find.byType(DecoratedBox)),
      );
      for (final box in decorations) {
        final decoration = box.decoration;
        if (decoration is BoxDecoration) {
          expect(
            decoration.color?.a ?? 0,
            lessThanOrEqualTo(.25),
            reason: type.toString(),
          );
        }
      }
    }
  });

  testWidgets('nested public card types share one live backdrop', (
    tester,
  ) async {
    final theme = TideTheme();
    addTearDown(theme.dispose);
    theme.configureBackgroundPreview(
      theme,
      path: 'fixture.png',
      opacity: .38,
      enableLiquidGlass: true,
    );
    await tester.pumpWidget(
      SkyTideThemeProvider(
        theme: theme,
        child: MaterialApp(
          home: Scaffold(
            body: FrostCard(
              child: Column(
                children: [
                  const GlassCard(child: Text('GlassCard')),
                  const TideMaterialCard(child: Text('Material card')),
                  TideDecoratedCard(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Text('Decorated card'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(TideLiveGlass), findsOneWidget);
  });

  testWidgets('Dashboard charts and API providers use the actual live lens', (
    tester,
  ) async {
    final sqlite = SqliteBridge();
    await tester.runAsync(() async {
      await sqlite.open();
      addTearDown(sqlite.close);
      await DBManager().insertKV(
        'provider_list',
        jsonEncode([
          {
            'id': 'fixture',
            'name': 'Test provider',
            'url': 'https://example.com',
            'models': 'test',
          },
        ]),
      );
    });
    final theme = TideTheme();
    addTearDown(theme.dispose);
    theme.configureBackgroundPreview(
      theme,
      path: 'fixture.png',
      opacity: .38,
      enableLiquidGlass: true,
    );
    Future<void> show(Widget page, Finder expected) async {
      await tester.pumpWidget(
        SkyTideThemeProvider(
          theme: theme,
          child: MaterialApp(home: page),
        ),
      );
      for (var i = 0; i < 80 && expected.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(expected, findsOneWidget);
      expect(
        find.ancestor(of: expected, matching: find.byType(TideCardLens)),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    }

    await show(const DataDashboardPage(), find.text('消耗 Token'));
    await show(const ApiSettingsPage(), find.text('Test provider'));
  });
}
