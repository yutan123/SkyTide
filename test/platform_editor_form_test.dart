import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/app_navigation.dart';
import 'package:skytide/platform_editor_form.dart';
import 'package:skytide/ui_components.dart';

void main() {
  testWidgets('requires a selection and returns it only after confirmation', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(navigatorKey: appNavigatorKey, home: const Scaffold()),
    );
    final reply = showPlatformEditorForm(
      '插件 · example',
      '选择分类',
      '请选择一类表情',
      const [
        EditorField(
          'type',
          '分类',
          'single',
          options: ['开心', '惊讶'],
          required: true,
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.text('请求来源：插件 · example'), findsOneWidget);
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(find.text('请选择一项'), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    await tester.tap(find.text('请选择'));
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is TideDialogSurface && widget.kind == TideDialogKind.choice,
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('惊讶').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(await reply, {'type': '惊讶'});
  });

  testWidgets('multi-select keeps a draft until Apply and form confirmation', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(navigatorKey: appNavigatorKey, home: const Scaffold()),
    );
    final reply = showPlatformEditorForm('插件', '挑选方案', '请选择', const [
      EditorField(
        'choices',
        '方案',
        'multi',
        options: ['方案 A', '方案 B'],
        required: true,
      ),
    ]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('请选择一项或多项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('方案 B'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle();
    expect(find.text('请选择一项或多项'), findsOneWidget);
    await tester.tap(find.text('请选择一项或多项'));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(FilledButton, '应用 (0)').evaluate().single.widget,
      isA<FilledButton>().having(
        (button) => button.onPressed,
        'onPressed',
        isNull,
      ),
    );
    await tester.tap(find.text('方案 B'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('方案 A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用 (2)'));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 项 · 方案 A、方案 B'), findsOneWidget);
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(await reply, {
      'choices': ['方案 A', '方案 B'],
    });
  });

  testWidgets(
    'long forms scroll without hiding actions, even above the keyboard',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 640);
      tester.binding.platformDispatcher.platformBrightnessTestValue =
          Brightness.dark;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      addTearDown(
        tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        MaterialApp(navigatorKey: appNavigatorKey, home: const Scaffold()),
      );
      final message = List.generate(
        24,
        (i) => '需要仔细阅读的请求内容 ${i + 1}',
      ).join('\n');
      final reply = showPlatformEditorForm('机器人', '长表单', message, const [
        EditorField('notes', '备注', 'multiline'),
        EditorField('count', '数量', 'number', required: true),
      ]);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.text(message)).maxLines, 4);
      final confirm = find.widgetWithText(FilledButton, '确认');
      await tester.tap(find.text('展开完整内容'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.text(message)).maxLines, isNull);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(find.text('请填写此项'), findsOneWidget);
      final field = find.byType(TextFormField).last;
      expect(field.hitTestable(), findsOneWidget);
      await tester.enterText(field, '2.5');
      tester.view.viewInsets = const FakeViewPadding(bottom: 255);
      await tester.pumpAndSettle();
      expect(tester.getBottomRight(confirm).dy, lessThanOrEqualTo(385));
      expect(tester.takeException(), isNull);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(await reply, {'count': 2.5});
    },
  );

  testWidgets('cancels the request when the app becomes hidden', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      MaterialApp(navigatorKey: appNavigatorKey, home: const Scaffold()),
    );
    final reply = showPlatformEditorForm(
      '机器人 · example',
      '允许修改？',
      '修改设置',
      const [
        EditorField('choice', '分类', 'single', options: ['待选择']),
      ],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('请选择'));
    await tester.pumpAndSettle();
    expect(find.text('待选择'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pumpAndSettle();
    expect(await reply, isNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('待选择'), findsNothing);
    expect(find.text('SkyTide 平台编辑器'), findsNothing);
  });
}
