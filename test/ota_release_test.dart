import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/ota_release.dart';

void main() {
  Map<String, dynamic> release({
    required String tag,
    bool draft = false,
    bool prerelease = false,
    List<Map<String, String>> assets = const [
      {
        'name': 'SkyTide.apk',
        'browser_download_url': 'https://example.com/SkyTide.apk',
      },
    ],
  }) {
    return {
      'tag_name': tag,
      'draft': draft,
      'prerelease': prerelease,
      'assets': assets,
    };
  }

  group('OTA manifest', () {
    final manifest = <String, dynamic>{
      'versionCode': 7,
      'versionName': '1.2.0',
      'downloadUrl': 'https://example.com/share/123',
      'releaseNotes': '更新说明',
    };

    test('compares build codes and accepts an HTTPS share page', () {
      final release = OtaRelease.fromManifest(manifest)!;
      expect(release.isNewerThan('1.2.0', '6'), isTrue);
      expect(release.isNewerThan('1.0.0', '7'), isFalse);
      expect(release.downloadUrl.path, '/share/123');
      expect(release.releaseNotes, '更新说明');
    });

    test('recognizes no release without treating it as an error', () {
      expect(
        OtaRelease.fromManifest(<String, dynamic>{
          'versionCode': null,
          'versionName': null,
          'downloadUrl': null,
          'releaseNotes': '',
        }),
        isNull,
      );
    });

    test(
      'retains the legacy URL and adds unique safe routes in manifest order',
      () {
        final info = OtaRelease.fromManifest({
          ...manifest,
          'downloadUrls': [
            manifest['downloadUrl'],
            'https://second.example/a.apk',
            'http://insecure.example/a.apk',
            'https://user@unsafe.example/a.apk',
            'https://third.example/a.apk',
            'https://fourth.example/a.apk',
          ],
        })!;
        expect(info.routes.map((url) => url.host), [
          'example.com',
          'second.example',
          'third.example',
          'fourth.example',
        ]);
        expect(
          OtaRelease.fromManifest(info.toDownloadRecord())!.routes,
          info.routes,
        );
      },
    );

    test('rejects invalid update links', () {
      expect(
        () => OtaRelease.fromManifest({
          ...manifest,
          'downloadUrl': 'file:///app.apk',
        }),
        throwsFormatException,
      );
    });

    test('keeps legacy manifests usable as a single package', () {
      final release = OtaRelease.fromManifest(manifest)!;
      final package = release.choices.single;
      expect(package.fileName, 'SkyTide.apk');
      expect(package.abi, 'universal');
      expect(release.forPackage(package).routes, release.routes);
    });

    test('recommends in device ABI order, then falls back to universal', () {
      OtaPackage package(String abi) => OtaPackage(
        fileName: '$abi.apk',
        abi: abi,
        downloadUrl: Uri.https('download.example', '/$abi.apk'),
      );
      final arm32 = package('armeabi-v7a');
      final arm64 = package('arm64-v8a');
      final universal = package('universal');
      final packages = [universal, arm32, arm64];
      expect(
        OtaPackage.recommend(packages, ['arm64-v8a', 'armeabi-v7a']),
        arm64,
      );
      expect(OtaPackage.recommend(packages, ['armeabi-v7a']), arm32);
      expect(OtaPackage.recommend(packages, ['x86_64']), universal);
      expect(OtaPackage.recommend([arm64], ['armeabi-v7a']), isNull);
    });

    test('checks the selected build code and restores only its routes', () {
      final data = {
        ...manifest,
        'packages': [
          {
            'fileName': 'SkyTide.apk',
            'abi': 'universal',
            'downloadUrl': 'https://example.com/universal.apk',
          },
          {
            'fileName': 'SkyTide-arm64-v8a.apk',
            'abi': 'arm64-v8a',
            'versionCode': 8,
            'downloadUrl': 'https://example.com/arm.apk',
            'downloadUrls': ['https://mirror.example/arm.apk'],
          },
        ],
      };
      final release = OtaRelease.fromManifest(data)!;
      expect(release.availableFor('1.2.0', '7'), isNull);
      final available = release.availableFor('1.1.0', '7')!;
      final selected = available.forPackage(available.choices.single);
      final restored = OtaRelease.fromManifest(selected.toDownloadRecord())!;
      expect(restored.choices.single.abi, 'arm64-v8a');
      expect(restored.versionCode, 8);
      expect(restored.routes.map((url) => url.path), ['/arm.apk', '/arm.apk']);
    });
  });

  group('OtaReleasePicker', () {
    test('strips v prefixes and build metadata', () {
      expect(OtaReleasePicker.versionOf({'tag_name': 'v1.0.2+3'}), '1.0.2');
    });

    test('accepts canonical SkyTide APK names regardless of case', () {
      final urls = OtaReleasePicker.apkUrls({
        'assets': [
          {
            'name': 'other.apk',
            'browser_download_url': 'https://example.com/other.apk',
          },
          {
            'name': 'SKYTIDE.APK',
            'browser_download_url': 'https://example.com/SkyTide.apk',
          },
          {
            'name': 'SkyTide-arm64-v8a.apk',
            'browser_download_url': 'https://example.com/SkyTide-arm64-v8a.apk',
          },
        ],
      });
      expect(urls, [
        'https://example.com/SkyTide.apk',
        'https://example.com/SkyTide-arm64-v8a.apk',
      ]);
      expect(
        OtaReleasePicker.apkUrls(
          release(
            tag: 'v1.1.0',
            assets: const [
              {
                'name': 'TideBot.apk',
                'browser_download_url': 'https://example.com/TideBot.apk',
              },
            ],
          ),
        ),
        isEmpty,
      );
    });

    test('skips drafts, prereleases and releases without apk', () {
      final picked = OtaReleasePicker.pickLatest([
        release(tag: 'v1.2.0', draft: true),
        release(tag: 'v1.1.0', prerelease: true),
        release(tag: 'v1.0.9', assets: const []),
        release(tag: 'v1.0.3'),
        release(tag: 'v1.0.1'),
      ]);
      expect(picked?['tag_name'], 'v1.0.3');
    });

    test('returns null when no published apk exists', () {
      expect(
        OtaReleasePicker.pickLatest([
          release(tag: 'v2.0.0', draft: true),
          release(tag: 'v2.0.0-beta', prerelease: true),
        ]),
        isNull,
      );
    });
  });
}
