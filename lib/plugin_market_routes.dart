import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

const marketProbeTimeout = Duration(seconds: 3);

/// Only proxy public GitHub market resources. The first-party proxy serves
/// raw files through github.com/.../raw/..., not raw.githubusercontent.com.
List<Uri> marketRoutes(Uri source, {List<String>? githubRawPath}) {
  final cloudflare = Uri(
    scheme: 'https',
    host: 'download.skytide.asia',
    pathSegments: githubRawPath == null
        ? [source.host, ...source.pathSegments]
        : ['github.com', ...githubRawPath],
  );
  return [
    source,
    cloudflare,
    for (final host in ['ghproxy.net', 'gh-proxy.com', 'ghfast.top'])
      Uri.parse('https://$host/$source'),
  ];
}

/// For small objects the download itself is the probe. Keep only the first
/// valid response and close all other connections, including slow routes.
Future<T> raceMarketRoutes<T>({
  required List<Uri> routes,
  required Future<T> Function(HttpClientResponse) read,
  Duration timeout = const Duration(seconds: 8),
}) async {
  if (routes.isEmpty) throw const HttpException('没有可用的下载线路');
  final result = Completer<T>();
  final clients = <HttpClient>{};
  var remaining = routes.length;
  for (final route in routes) {
    final client = HttpClient()..connectionTimeout = timeout;
    clients.add(client);
    unawaited(() async {
      try {
        final value = await _read(client, route, read).timeout(timeout);
        if (!result.isCompleted) result.complete(value);
      } catch (error, stack) {
        if (--remaining == 0 && !result.isCompleted) {
          result.completeError(error, stack);
        }
      } finally {
        clients.remove(client);
        client.close(force: true);
      }
    }());
  }
  try {
    return await result.future;
  } finally {
    for (final client in clients.toList()) {
      client.close(force: true);
    }
  }
}

Future<Uint8List> readMarketBytes(
  HttpClientResponse response,
  int limit,
) async {
  if (response.contentLength > limit) {
    throw const FormatException('市场文件超过大小限制');
  }
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in response) {
    if (bytes.length + chunk.length > limit) {
      throw const FormatException('市场文件超过大小限制');
    }
    bytes.add(chunk);
  }
  return bytes.takeBytes();
}

/// Rank valid ZIP samples by elapsed time. Leave failed/slow routes behind
/// them in original order so download can still succeed if Range is blocked.
Future<List<Uri>> rankMarketZipRoutes(
  List<Uri> routes, {
  Duration timeout = marketProbeTimeout,
  void Function()? checkCancelled,
  void Function()? Function(void Function())? listenForCancellation,
}) async {
  const sampleBytes = 64 * 1024;
  final samples = await Future.wait([
    for (var i = 0; i < routes.length; i++)
      () async {
        final watch = Stopwatch()..start();
        try {
          await readMarketRoute(
            routes: [routes[i]],
            timeout: timeout,
            connectionTimeout: timeout,
            totalTimeout: timeout,
            checkCancelled: checkCancelled,
            listenForCancellation: listenForCancellation,
            acceptedStatusCodes: const {200, 206},
            configure: (request) {
              request.headers
                ..set(HttpHeaders.rangeHeader, 'bytes=0-${sampleBytes - 1}')
                ..set(HttpHeaders.acceptEncodingHeader, 'identity');
            },
            read: (response) async {
              int? expected;
              if (response.statusCode == 206) {
                final range = RegExp(r'^bytes 0-(\d+)/(\d+|\*)$').firstMatch(
                  response.headers.value(HttpHeaders.contentRangeHeader) ?? '',
                );
                if (range == null) {
                  throw const FormatException('无效的 ZIP 线路样本');
                }
                expected = int.parse(range[1]!) + 1;
                if (expected < sampleBytes &&
                    int.tryParse(range[2]!) != expected) {
                  throw const FormatException('ZIP 样本不完整');
                }
              }
              var count = 0;
              const magic = [0x50, 0x4b, 0x03, 0x04];
              await for (final chunk in response) {
                for (var j = 0; j < chunk.length && count + j < 4; j++) {
                  if (chunk[j] != magic[count + j]) {
                    throw const FormatException('无效的 ZIP 线路样本');
                  }
                }
                count += chunk.length;
                if (count >= sampleBytes) return;
              }
              if (count < 4 || (expected != null && count != expected)) {
                throw const FormatException('ZIP 样本不完整');
              }
            },
          );
          return (i, watch.elapsedMicroseconds);
        } catch (_) {
          return (i, null);
        }
      }(),
  ]);
  checkCancelled?.call();
  final ranked = samples.where((sample) => sample.$2 != null).toList()
    ..sort((a, b) {
      final elapsed = a.$2!.compareTo(b.$2!);
      return elapsed == 0 ? a.$1.compareTo(b.$1) : elapsed;
    });
  return [
    for (final sample in ranked) routes[sample.$1],
    for (final sample in samples)
      if (sample.$2 == null) routes[sample.$1],
  ];
}

Future<T> _read<T>(
  HttpClient client,
  Uri route,
  Future<T> Function(HttpClientResponse) read, {
  Duration? timeout,
  Set<int> acceptedStatusCodes = const {HttpStatus.ok},
  void Function(HttpClientRequest)? configure,
}) async {
  final opening = client.getUrl(route);
  final request = await (timeout == null ? opening : opening.timeout(timeout));
  configure?.call(request);
  final closing = request.close();
  final response = await (timeout == null ? closing : closing.timeout(timeout));
  if (!acceptedStatusCodes.contains(response.statusCode)) {
    throw HttpException('HTTP ${response.statusCode}', uri: route);
  }
  return read(response);
}

/// Try each mirror until its response has been fully read and validated.
Future<T> readMarketRoute<T>({
  required Iterable<Uri> routes,
  required Future<T> Function(HttpClientResponse) read,
  required Duration timeout,
  required Duration connectionTimeout,
  Duration? totalTimeout,
  Set<int> acceptedStatusCodes = const {HttpStatus.ok},
  void Function(HttpClientRequest)? configure,
  void Function()? checkCancelled,
  void Function()? Function(void Function())? listenForCancellation,
}) async {
  Object? lastError;
  for (final route in routes) {
    checkCancelled?.call();
    final client = HttpClient()..connectionTimeout = connectionTimeout;
    void Function()? unlisten;
    try {
      unlisten = listenForCancellation?.call(() => client.close(force: true));
      final pending = _read(
        client,
        route,
        read,
        timeout: timeout,
        acceptedStatusCodes: acceptedStatusCodes,
        configure: configure,
      );
      final result = await (totalTimeout == null
          ? pending
          : pending.timeout(totalTimeout));
      checkCancelled?.call();
      return result;
    } catch (error) {
      checkCancelled?.call();
      lastError = error;
    } finally {
      unlisten?.call();
      client.close(force: true);
    }
  }
  throw lastError ?? const HttpException('没有可用的下载线路');
}
