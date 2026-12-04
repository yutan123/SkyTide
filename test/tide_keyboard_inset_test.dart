import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/theme.dart';
import 'package:skytide/ui_components.dart';
import 'package:skytide/world_book_detail_page.dart';

import 'support/sqlite_bridge.dart';

void _phone(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 640);
  addTearDown(tester.view.resetViewInsets);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('a custom numeric dialog resizes without losing input focus', (
    tester,
  ) async {
    _phone(tester);
    const input = ValueKey('numeric-input');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => TideDialogs.show<void>(
                context: context,
                builder: (context) => TideDialogSurface(
                  child: TideDialogs.glassContent(
                    context: context,
                    children: [
                      const Text('自定义Token'),
                      const TextField(
                        key: input,
                        keyboardType: TextInputType.number,
                      ),
                      TideDialogs.glassButton(
                        '确定',
                        onTap: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final field = find.byKey(input);
    await tester.enterText(field, '16000');
    final before = tester.getTopLeft(field).dy;
    tester.view.viewInsets = const FakeViewPadding(bottom: 335);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(field).dy, lessThan(before));
    expect(tester.getBottomRight(field).dy, lessThan(305));
    expect(find.text('确定').hitTestable(), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
    expect(find.text('16000'), findsOneWidget);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(field).dy, closeTo(before, 1));
  });

  testWidgets('a sheet already open above the keyboard leaves room once', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTideSheet<void>(
                context: context,
                child: ListView(children: const [TextField()]),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final sheet = find.byType(ListView);
    await tester.tap(find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 390);
    await tester.pumpAndSettle();
    expect(tester.getBottomRight(sheet).dy, closeTo(250, 1));
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
  });

  testWidgets('world book scrolls the focused keywords above the keyboard', (
    tester,
  ) async {
    _phone(tester);
    final sqlite = SqliteBridge();
    await tester.runAsync(sqlite.open);
    addTearDown(sqlite.close);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        SkyTideThemeProvider(
          theme: TideTheme(),
          child: const MaterialApp(
            home: WorldBookDetailPage(botId: 'test', botName: '小天'),
          ),
        ),
      );
      for (var i = 0; i < 100 && find.text('添加条目').evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
        await tester.pump(const Duration(milliseconds: 16));
      }
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加条目'));
    await tester.pumpAndSettle();
    final form = find.byType(TideDialogSurface);
    final fields = find.descendant(of: form, matching: find.byType(TextField));
    final keywords = fields.last;
    await tester.ensureVisible(keywords);
    await tester.pumpAndSettle();
    await tester.enterText(keywords, '测试关键词');
    expect(tester.getBottomRight(keywords).dy, greaterThan(320));
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(tester.getBottomRight(keywords).dy, lessThan(320));
    expect(keywords.hitTestable(), findsOneWidget);
    expect(find.text('测试关键词'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
