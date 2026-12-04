import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/plugin_market.dart';
import 'package:skytide/plugin_market_routes.dart';
import 'package:skytide/plugin_operation.dart';

void main() {
  test('first-party routes use the new repository and supported raw paths', () {
    final index = PluginMarket.indexRoutes;
    expect(index, hasLength(5));
    expect(
      index.first.path,
      '/yutan123/SkyTide-plugins/main/market/index.json',
    );
    expect(
      index[1].toString(),
      'https://download.skytide.asia/github.com/yutan123/SkyTide-plugins'
      '/raw/refs/heads/main/market/index.json',
    );
    const commit = '0123456789abcdef0123456789abcdef01234567';
    final plugin = MarketPlugin({
      'id': 'skytide_sample',
      'name': 'Sample',
      'author': 'Author',
      'description': 'Sample plugin',
      'repository': 'https://github.com/example/plugin',
      'version': '1.0.0',
      'commit': commit,
      'icon': 'assets/icon.webp',
    });
    expect(
      PluginMarket.iconRoutes(plugin)[1].toString(),
      'https://download.skytide.asia/github.com/example/plugin/raw/'
      '$commit/assets/icon.webp',
    );
    expect(
      marketRoutes(plugin.archiveUrl)[1].toString(),
      'https://download.skytide.asia/github.com/example/plugin/archive/'
      '$commit.zip',
    );
  });

  late HttpServer server;
  setUp(
    () async => server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
  );
  tearDown(() async => server.close(force: true));

  Uri route(String path) => Uri.http('127.0.0.1:${server.port}', path);

  test(
    'small file race keeps first valid body, not first headers or HTML',
    () async {
      server.listen((request) async {
        final response = request.response;
        if (request.uri.path == '/slow') {
          await Future<void>.delayed(const Duration(milliseconds: 160));
        }
        response.write(switch (request.uri.path) {
          '/html' => '<!doctype html>',
          '/slow' => '{"winner":false}',
          _ => '{"winner":true}',
        });
        await response.close();
      });
      final winner = await raceMarketRoutes(
        routes: [route('/html'), route('/slow'), route('/valid')],
        read: (response) async =>
            jsonDecode(utf8.decode(await readMarketBytes(response, 1024)))
                as Map<String, dynamic>,
      );
      expect(winner['winner'], isTrue);
    },
  );

  test(
    'ZIP range ranks viable mirrors; full download still falls back',
    () async {
      final opened = <String>[];
      final ranges = <String?>[];
      server.listen((request) async {
        final path = request.uri.path;
        final range = request.headers.value(HttpHeaders.rangeHeader);
        final response = request.response;
        if (range == null) {
          opened.add(path);
          response.write(path == '/direct' ? 'validated ZIP' : 'bad package');
        } else {
          ranges.add(range);
          if (path == '/direct') {
            await Future<void>.delayed(const Duration(milliseconds: 140));
          }
          final bytes = path == '/html'
              ? ascii.encode('<html>')
              : [0x50, 0x4b, 3, 4, 5];
          if (path == '/proxy') {
            response.statusCode = 206;
            response.headers.set(HttpHeaders.contentRangeHeader, 'bytes 0-4/5');
          }
          response.add(bytes);
        }
        await response.close();
      });
      final ranked = await rankMarketZipRoutes([
        route('/direct'),
        route('/html'),
        route('/proxy'),
      ]);
      expect(ranges, everyElement('bytes=0-65535'));
      expect(ranges, hasLength(3));
      expect(ranked.map((url) => url.path), ['/proxy', '/direct', '/html']);
      final result = await readMarketRoute(
        routes: ranked,
        timeout: const Duration(seconds: 1),
        connectionTimeout: const Duration(seconds: 1),
        read: (response) async {
          final text = utf8.decode(await readMarketBytes(response, 1024));
          if (text != 'validated ZIP')
            throw const FormatException('invalid ZIP');
          return text;
        },
      );
      expect(result, 'validated ZIP');
      expect(opened, ['/proxy', '/direct']);
    },
  );

  test('cancelling a ZIP probe does not turn into fallback', () async {
    final operation = PluginOperation();
    addTearDown(operation.dispose);
    server.listen((_) => operation.cancel());
    final future = rankMarketZipRoutes(
      [route('/one'), route('/two')],
      checkCancelled: operation.check,
      listenForCancellation: operation.listen,
    );
    await expectLater(future, throwsA(isA<PluginOperationCancelled>()));
  });

  test('icon race rejects HTML even when it is served with HTTP 200', () async {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4'
      'z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==',
    );
    server.listen((request) async {
      if (request.uri.path == '/image') {
        request.response.add(png);
      } else {
        request.response.write('<!doctype html>');
      }
      await request.response.close();
    });
    expect(
      await PluginMarket.loadIcon([route('/html'), route('/image')]),
      orderedEquals(png),
    );
  });
}
