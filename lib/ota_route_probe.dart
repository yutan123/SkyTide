import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Tests the actual APK path, including HTTPS redirects. A server that ignores
/// Range never makes us buffer its whole APK.
class OtaRouteProbe {
  OtaRouteProbe({http.Client Function()? client})
    : _client = client ?? http.Client.new;
  static const sampleBytes = 128 * 1024;
  final http.Client Function() _client;
  final _active = <http.Client>{};
  bool _closed = false;

  Future<int?> fastest(List<Uri> routes) async {
    if (_closed) return null;
    final samples = await Future.wait(routes.map(_sample));
    int? best;
    for (var index = 0; index < samples.length; index++) {
      final elapsed = samples[index];
      if (elapsed != null && (best == null || elapsed < samples[best]!)) {
        best = index;
      }
    }
    return _closed ? null : best;
  }

  Future<int?> _sample(Uri url) async {
    final client = _client();
    _active.add(client);
    final watch = Stopwatch()..start();
    try {
      final valid = await _read(
        client,
        url,
      ).timeout(const Duration(seconds: 5));
      return valid ? watch.elapsedMicroseconds : null;
    } catch (_) {
      return null;
    } finally {
      _active.remove(client);
      client.close();
    }
  }

  Future<bool> _read(http.Client client, Uri url) async {
    var target = url;
    for (var redirects = 0; redirects <= 5; redirects++) {
      final response = await client.send(
        http.Request('GET', target)
          ..followRedirects = false
          ..headers['Range'] = 'bytes=0-${sampleBytes - 1}'
          ..headers['Accept-Encoding'] = 'identity',
      );
      if (const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
        await response.stream.listen(null).cancel();
        final location = response.headers['location'];
        if (location == null) return false;
        target = target.resolve(location);
        if (target.scheme != 'https' ||
            target.host.isEmpty ||
            target.userInfo.isNotEmpty)
          return false;
        continue;
      }
      if (response.statusCode != 200 &&
          (response.statusCode != 206 ||
              !(response.headers['content-range'] ?? '').startsWith(
                'bytes 0-',
              ))) {
        await response.stream.listen(null).cancel();
        return false;
      }
      var read = 0;
      final magic = Uint8List(4);
      await for (final chunk in response.stream) {
        for (var i = 0; i < chunk.length && read + i < magic.length; i++) {
          magic[read + i] = chunk[i];
        }
        read += chunk.length;
        if (read >= 4 &&
            (magic[0] != 0x50 ||
                magic[1] != 0x4b ||
                magic[2] != 3 ||
                magic[3] != 4))
          return false;
        if (read >= sampleBytes) return true;
      }
      return false;
    }
    return false;
  }

  void close() {
    _closed = true;
    for (final client in _active.toList()) {
      client.close();
    }
  }
}
