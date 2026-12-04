import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:skytide/chat_background_page.dart';
import 'package:skytide/theme.dart';

void main() {
  testWidgets('storage failure ends loading and retry attempts another read', (
    tester,
  ) async {
    databaseFactory = databaseFactorySqflitePlugin;
    var attempts = 0;
    const channel = MethodChannel('com.tekartik.sqflite');
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final support = Directory.systemTemp.createTempSync('skytide-chat-bg-');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (_) async => support.path);
    addTearDown(() {
      messenger.setMockMethodCallHandler(paths, null);
      support.deleteSync();
    });
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      attempts++;
      throw PlatformException(code: 'storage_unavailable');
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    final error = find.text('聊天背景读取失败，请重试');
    Future<void> waitForError() async {
      for (var i = 0; i < 100 && error.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(error, findsOneWidget);
    }

    await tester.runAsync(() async {
      await tester.pumpWidget(
        SkyTideThemeProvider(
          theme: TideTheme(),
          child: const MaterialApp(home: ChatBackgroundPage()),
        ),
      );
    });
    await waitForError();
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('聊天背景读取失败，请重试'), findsOneWidget);
    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNull,
    );
    final beforeRetry = attempts;
    await tester.runAsync(() async {
      await tester.tap(find.text('重试'));
      await tester.pump();
    });
    await waitForError();
    await tester.pumpAndSettle();
    expect(attempts, greaterThan(beforeRetry));
    expect(find.text('聊天背景读取失败，请重试'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
