import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:skytide/ota_update.dart';

void main() {
  testWidgets(
    'downloads in app, reopens from background and switches or cancels',
    (tester) async {
      const channel = MethodChannel('skytide.native.channel');
      final messenger = tester.binding.defaultBinaryMessenger;
      String? record;
      var starts = 0;
      var cancels = 0;
      String? browser;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'otaSupportedAbis':
            return ['arm64-v8a', 'armeabi-v7a'];
          case 'otaDownloadStart':
            starts++;
            record = (call.arguments as Map)['record'] as String;
            return null;
          case 'otaDownloadStatus':
            return record == null
                ? null
                : {
                    'record': record,
                    'state': 'running',
                    'bytes': 25,
                    'total': 100,
                  };
          case 'otaDownloadCancel':
            cancels++;
            record = null;
            return null;
          case 'openUpdateInBrowser':
            browser = (call.arguments as Map)['url'] as String;
            return null;
          default:
            throw StateError('Unexpected method: ${call.method}');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      PackageInfo.setMockInitialValues(
        appName: 'SkyTide',
        packageName: 'skytide',
        version: '1.0.0',
        buildNumber: '1',
        buildSignature: '',
      );
      var checks = 0;
      const name = 'SkyTide-armeabi-v7a.apk';
      final routes = [
        for (var i = 1; i <= 4; i++) 'https://route$i.example/$name',
      ];
      const arm64 = 'https://other.example/SkyTide-arm64-v8a.apk';
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => http.runWithClient(
                  () => OtaUpdate.checkNow(context),
                  () => MockClient((request) async {
                    if (request.url.path == '/api/OTA') {
                      checks++;
                      return http.Response(
                        jsonEncode({
                          'versionCode': 2,
                          'versionName': '2.0.0',
                          'downloadUrl': 'https://other.example/SkyTide.apk',
                          'releaseNotes': 'New',
                          'packages': [
                            {
                              'fileName': 'SkyTide-arm64-v8a.apk',
                              'abi': 'arm64-v8a',
                              'downloadUrl': arm64,
                            },
                            {
                              'fileName': name,
                              'abi': 'armeabi-v7a',
                              'versionCode': 3,
                              'downloadUrl': routes.first,
                              'downloadUrls': routes,
                            },
                          ],
                        }),
                        200,
                      );
                    }
                    return http.Response('Not a valid sample', 503);
                  }),
                ),
                child: const Text('Check'),
              ),
            ),
          ),
        ),
      );

      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await tap('Check');
      expect(find.widgetWithText(OutlinedButton, '推荐'), findsOneWidget);
      expect(
        find.descendant(
          of: find.widgetWithText(OutlinedButton, 'SkyTide-arm64-v8a.apk'),
          matching: find.text('推荐'),
        ),
        findsOneWidget,
      );
      expect(find.text('去下载').hitTestable(), findsNothing);
      expect(starts, 0);
      await tap(name);
      await tap('去下载');
      expect(find.text('正在下载 · 25%'), findsOneWidget);
      expect(find.text('安装包：$name'), findsOneWidget);
      expect(jsonDecode(record!)['downloadUrls'], routes);
      expect(jsonDecode(record!)['versionCode'], 3);
      expect(starts, 1);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(cancels, 0);
      expect(find.text('发现新版本 2.0.0'), findsNothing);
      await tap('Check');
      expect(checks, 1);
      expect(find.text('安装包：$name'), findsOneWidget);
      expect(find.text('正在下载 · 25%'), findsOneWidget);
      await tester.tap(find.byTooltip('更换线路'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckedPopupMenuItem<int>, '线路四'));
      await tester.pumpAndSettle();
      expect(jsonDecode(record!)['selectedUrl'], routes.last);
      expect(starts, 2);
      await tap('浏览器下载');
      expect(browser, routes.last);
      expect(cancels, 1);

      await tap('Check');
      await tap(name);
      await tap('去下载');
      await tester.tap(find.byTooltip('取消下载'));
      await tester.pumpAndSettle();
      expect(cancels, 2);
      expect(record, isNull);
      expect(find.text('发现新版本 2.0.0'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('manual check can cancel and retry without late update prompts', (
    tester,
  ) async {
    const channel = MethodChannel('skytide.native.channel');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    PackageInfo.setMockInitialValues(
      appName: 'SkyTide',
      packageName: 'skytide',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    final pending = Completer<http.Response>();
    final requests = <Uri>[];
    final clients = <_TrackedClient>[];
    final response = http.Response(
      '{"versionCode":2,"versionName":"2.0.0",'
      '"downloadUrl":"https://example.com/app.apk","releaseNotes":"New"}',
      200,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  http.runWithClient(() => OtaUpdate.checkNow(context), () {
                    final client = _TrackedClient((request) {
                      requests.add(request.url);
                      return requests.length == 1
                          ? pending.future
                          : Future.value(response);
                    });
                    clients.add(client);
                    return client;
                  }),
              child: const Text('Check'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Check'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('正在检测新版本…'), findsOneWidget);
    expect(requests, hasLength(1));

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(clients.first.closed, isTrue);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    pending.complete(response);
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));
    expect(find.text('发现新版本 2.0.0'), findsNothing);

    await tester.tap(find.text('Check'));
    await tester.pumpAndSettle();
    expect(requests, hasLength(2));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('发现新版本 2.0.0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _TrackedClient extends MockClient {
  _TrackedClient(super.fn);
  bool closed = false;

  @override
  void close() {
    closed = true;
    super.close();
  }
}
