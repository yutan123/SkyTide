import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:skytide/ota_route_probe.dart';

void main() {
  test(
    'uses bounded APK samples, skips HTML and ranks the reachable routes',
    () async {
      final apk = Uint8List(OtaRouteProbe.sampleBytes)
        ..setAll(0, [80, 75, 3, 4]);
      final requested = <String>[];
      final probe = OtaRouteProbe(
        client: () => MockClient((request) async {
          requested.add(request.url.host);
          expect(request.headers['range'], 'bytes=0-131071');
          expect(request.followRedirects, false);
          switch (request.url.host) {
            case 'redirect.example':
              return http.Response(
                '',
                302,
                headers: {'location': 'http://blocked.example/apk'},
              );
            case 'html.example':
              return http.Response('<html>not an apk</html>', 200);
            case 'slow.example':
              await Future<void>.delayed(const Duration(milliseconds: 50));
              return http.Response.bytes(apk, 200);
            default:
              return http.Response.bytes(
                apk,
                206,
                headers: {'content-range': 'bytes 0-131071/401349446'},
              );
          }
        }),
      );
      addTearDown(probe.close);
      expect(
        await probe.fastest([
          Uri.https('redirect.example', '/apk'),
          Uri.https('slow.example', '/apk'),
          Uri.https('html.example', '/apk'),
          Uri.https('fast.example', '/apk'),
        ]),
        3,
      );
      expect(requested, isNot(contains('blocked.example')));
    },
  );
}
