import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/plugin_market_icon_cache.dart';

void main() {
  final url = Uri.parse('https://example.test/repo/commit-1/icon.png');
  final url2 = Uri.parse('https://example.test/repo/commit-2/icon.png');
  final original = Uint8List.fromList([1, 2, 3]);
  final updated = Uint8List.fromList([1, 2, 4]);
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('market-icons-test');
  });
  tearDown(() => directory.delete(recursive: true));

  PluginMarketIconCache cache(MarketIconDownload download) =>
      PluginMarketIconCache(
        directory: () async => directory,
        download: download,
        validate: (bytes) async {
          if (bytes.firstOrNull != 1) throw const FormatException('bad icon');
        },
      );

  test(
    'prewarm and foreground share one download; reopen reads from disk',
    () async {
      final started = Completer<void>();
      final download = Completer<Uint8List>();
      var calls = 0;
      final first = cache((_) {
        calls++;
        started.complete();
        return download.future;
      });
      final prewarm = first.get(url, [url], priority: false);
      await started.future;
      final foreground = first.get(url, [url]);
      expect(foreground, same(prewarm));
      download.complete(original);
      expect(await foreground, same(original));
      expect(first.peek(url), same(original));
      expect(await first.get(url, [url]), same(original));
      expect(calls, 1);

      final reopened = cache((_) async {
        calls++;
        return updated;
      });
      expect(await reopened.get(url, [url]), orderedEquals(original));
      expect(calls, 1);
      expect(await reopened.get(url2, [url2]), same(updated));
      expect(calls, 2);
      expect(reopened.peek(url), orderedEquals(original));
    },
  );

  test('a corrupt disk entry is downloaded again', () async {
    await cache((_) async => original).get(url, [url]);
    final file =
        await directory.list().where((entry) => entry is File).single as File;
    await file.writeAsBytes([0]);
    expect(await cache((_) async => updated).get(url, [url]), same(updated));
    expect(await file.readAsBytes(), orderedEquals(updated));
  });

  test(
    'foreground promotes a queued warmup and concurrency stays bounded',
    () async {
      final arrivals = <Uri>[];
      final blocked = Completer<void>();
      final firstDone = Completer<void>();
      final promotedStarted = Completer<void>();
      final fourStarted = Completer<void>();
      final iconCache = cache((routes) async {
        final key = routes.single;
        arrivals.add(key);
        if (arrivals.length == 4) fourStarted.complete();
        if (arrivals.length == 5) promotedStarted.complete();
        if (arrivals.length == 1) {
          await firstDone.future;
        } else {
          await blocked.future;
        }
        return original;
      });
      final urls = [
        for (var i = 0; i < 9; i++) url.replace(path: '/$i/icon.png'),
      ];
      final jobs = [
        for (final key in urls) iconCache.get(key, [key], priority: false),
      ];
      await fourStarted.future;
      expect(arrivals, hasLength(4));
      expect(iconCache.get(urls.last, [urls.last]), same(jobs.last));
      firstDone.complete();
      await promotedStarted.future;
      expect(arrivals[4], urls.last);
      blocked.complete();
      await Future.wait(jobs);
      expect(arrivals, hasLength(urls.length));
    },
  );
}
