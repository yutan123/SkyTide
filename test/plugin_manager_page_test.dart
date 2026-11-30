import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skytide/builtin_platform_editor.dart';
import 'package:skytide/db.dart';
import 'package:skytide/plugin_manager_page.dart';
import 'package:skytide/plugin_market.dart';
import 'package:skytide/plugin_system.dart';
import 'package:skytide/tide_glass_island.dart';

import 'support/sqlite_bridge.dart';

Future<void> _installFixture(String id, bool enabled) async {
  final manifest = {
    'id': id,
    'name': id,
    'author': 'Fixture',
    'version': '1.0.0',
  };
  final row = <String, dynamic>{
    ...manifest,
    'description': '普通插件',
    'manifest_json': jsonEncode(manifest),
    'enabled': enabled ? 1 : 0,
    'updated_at': DateTime.now().millisecondsSinceEpoch,
  };
  await (await PluginSystem.instance.packageFor(row)).directory.create();
  await DBManager().savePlugin(row);
}

void main() {
  testWidgets('built-in card keeps standard spacing and stays last on reload', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(450, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final sqlite = SqliteBridge();
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() async {
      await sqlite.open();
      addTearDown(sqlite.close);
      await _installFixture('test.enabled', true);
      await _installFixture('test.disabled', false);
      await tester.pumpWidget(const MaterialApp(home: PluginManagerPage()));
      await PluginMarket.instance.refresh();
    });

    final builtIn = find.byKey(const ValueKey(BuiltinPlatformEditor.id));
    final enabled = find.byKey(const ValueKey('test.enabled'));
    final disabled = find.byKey(const ValueKey('test.disabled'));
    final added = find.byKey(const ValueKey('test.added'));
    final enableTools = find.byTooltip('启用机器人工具');
    final disableTools = find.byTooltip('停用机器人工具');

    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 150; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (finder.evaluate().isNotEmpty) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      expect(finder, findsOneWidget);
    }

    void after(Finder lower, Finder upper) {
      expect(
        tester.getTopLeft(lower).dy,
        greaterThan(tester.getTopLeft(upper).dy),
      );
    }

    await waitFor(builtIn);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(TideGlassIsland), findsNWidgets(2));
    expect(find.text('插件'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('导入插件 ZIP'), findsOneWidget);
    after(disabled, enabled);
    after(builtIn, disabled);
    expect(tester.getSize(builtIn), tester.getSize(enabled));
    expect(find.text('SkyTide · 版本:1.0.0', findRichText: true), findsOneWidget);
    for (final tooltip in ['从本地 ZIP 更新', '卸载插件', '选择启用的机器人']) {
      expect(
        find.descendant(of: builtIn, matching: find.byTooltip(tooltip)),
        findsNothing,
      );
    }
    await tester.runAsync(() => tester.tap(disableTools));
    await waitFor(enableTools);
    after(builtIn, disabled);

    await tester.runAsync(() async {
      await _installFixture('test.added', true);
      await tester
          .widget<RefreshIndicator>(find.byType(RefreshIndicator))
          .onRefresh();
    });
    await waitFor(added);
    after(builtIn, added);
    await tester.runAsync(() => tester.tap(enableTools));
    await waitFor(disableTools);
    after(builtIn, added);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
