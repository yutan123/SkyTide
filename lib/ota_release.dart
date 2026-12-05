class OtaPackage {
  const OtaPackage({
    required this.fileName,
    required this.abi,
    required this.downloadUrl,
    this.versionCode,
    this.mirrors = const [],
  });

  final String fileName;
  final String abi;
  final int? versionCode;
  final Uri downloadUrl;
  final List<Uri> mirrors;

  static OtaPackage fromManifest(Object? value, int? defaultCode) {
    if (value is! Map) throw const FormatException('无效的 OTA 安装包');
    final name = value['fileName'];
    final abi = value['abi'];
    final code = value['versionCode'] ?? defaultCode;
    final url = value['downloadUrl'];
    final uri = url is String ? OtaRelease.httpsUrl(url) : null;
    if (name is! String ||
        !name.toLowerCase().endsWith('.apk') ||
        name.contains(RegExp(r'[/\\\x00-\x1f]')) ||
        abi is! String ||
        !RegExp(r'^[a-z0-9_-]+$').hasMatch(abi) ||
        (code != null && (code is! int || code < 1)) ||
        uri == null) {
      throw const FormatException('无效的 OTA 安装包信息');
    }
    return OtaPackage(
      fileName: name,
      abi: abi,
      versionCode: code as int?,
      downloadUrl: uri,
      mirrors: OtaRelease._parseMirrors(value['downloadUrls']),
    );
  }

  Map<String, Object?> toManifest() => {
    'fileName': fileName,
    'abi': abi,
    'versionCode': versionCode,
    'downloadUrl': downloadUrl.toString(),
    'downloadUrls': mirrors.map((url) => url.toString()).toList(),
  };

  String get edition => abiLabel(abi);

  static String abiLabel(String abi) => switch (abi) {
    'arm64-v8a' => 'ARM 64 位',
    'armeabi-v7a' => 'ARM 32 位',
    'x86_64' => 'x86 64 位',
    'x86' => 'x86 32 位',
    'universal' => '通用',
    _ => abi,
  };

  static OtaPackage? recommend(List<OtaPackage> packages, List<String> abis) {
    for (final abi in abis) {
      for (final package in packages) {
        if (package.abi == abi) return package;
      }
    }
    for (final package in packages) {
      if (package.abi == 'universal') return package;
    }
    return null;
  }
}

class OtaRelease {
  const OtaRelease({
    required this.versionName,
    required this.releaseNotes,
    required this.downloadUrl,
    this.versionCode,
    this.mirrors = const [],
    this.packages = const [],
  });

  final String versionName;
  final String releaseNotes;
  final Uri downloadUrl;
  final int? versionCode;
  final List<Uri> mirrors;
  final List<OtaPackage> packages;

  List<OtaPackage> get choices => packages.isNotEmpty
      ? packages
      : [
          OtaPackage(
            fileName:
                downloadUrl.pathSegments.lastOrNull?.toLowerCase().endsWith(
                      '.apk',
                    ) ==
                    true
                ? downloadUrl.pathSegments.last
                : 'SkyTide.apk',
            abi: 'universal',
            versionCode: versionCode,
            downloadUrl: downloadUrl,
            mirrors: mirrors,
          ),
        ];

  OtaRelease forPackage(OtaPackage package) => OtaRelease(
    versionName: versionName,
    releaseNotes: releaseNotes,
    versionCode: package.versionCode,
    downloadUrl: package.downloadUrl,
    mirrors: package.mirrors,
    packages: [package],
  );

  OtaRelease? availableFor(String installedVersion, String installedBuild) {
    final choices = this.choices;
    // Variant build codes can differ without representing a newer release.
    if (choices.map((package) => package.versionCode).toSet().length > 1 &&
        OtaReleasePicker.compareVersions(versionName, installedVersion) <= 0) {
      return null;
    }
    final available = choices
        .where(
          (package) =>
              forPackage(package).isNewerThan(installedVersion, installedBuild),
        )
        .toList();
    if (available.isEmpty) return null;
    return OtaRelease(
      versionName: versionName,
      releaseNotes: releaseNotes,
      versionCode: versionCode,
      downloadUrl: downloadUrl,
      mirrors: mirrors,
      packages: available,
    );
  }

  static const _assetPrefix = '/yutan123/SkyTide/releases/download/';

  List<Uri> get routes {
    final result = <Uri>{downloadUrl, ...mirrors};
    final path = downloadUrl.path;
    if (downloadUrl.host == 'github.com' && path.startsWith(_assetPrefix)) {
      result.add(Uri.https('download.skytide.asia', '/github.com$path'));
    } else if (downloadUrl.host == 'download.skytide.asia' &&
        path.startsWith('/github.com$_assetPrefix')) {
      result.add(Uri.https('github.com', path.substring('/github.com'.length)));
    }
    return result.take(8).toList(growable: false);
  }

  Map<String, Object?> toDownloadRecord() => {
    'versionName': versionName,
    'versionCode': versionCode,
    'releaseNotes': releaseNotes,
    'downloadUrl': downloadUrl.toString(),
    'downloadUrls': routes.map((url) => url.toString()).toList(),
    if (packages.isNotEmpty)
      'packages': packages.map((package) => package.toManifest()).toList(),
  };

  static OtaRelease? fromManifest(
    Object? data, {
    bool allowMissingCode = false,
  }) {
    if (data is! Map<String, dynamic>) {
      throw const FormatException('无效的 OTA 清单');
    }
    final code = data['versionCode'];
    final name = data['versionName'];
    final url = data['downloadUrl'];
    final notes = data['releaseNotes'];
    if (code == null && name == null && url == null && notes == '') {
      return null;
    }
    final uri = url is String ? httpsUrl(url) : null;
    if ((code == null ? !allowMissingCode : code is! int || code < 1) ||
        name is! String ||
        name.trim().isEmpty ||
        uri == null ||
        notes is! String) {
      throw const FormatException('无效的 OTA 版本信息');
    }
    final rawPackages = data['packages'];
    final packages = <OtaPackage>[];
    if (rawPackages != null) {
      if (rawPackages is! List || rawPackages.isEmpty) {
        throw const FormatException('无效的 OTA 安装包列表');
      }
      final names = <String>{};
      for (final raw in rawPackages) {
        final package = OtaPackage.fromManifest(raw, code as int?);
        if (!names.add(package.fileName.toLowerCase())) {
          throw const FormatException('OTA 安装包文件名重复');
        }
        packages.add(package);
      }
    }
    return OtaRelease(
      versionName: name.trim(),
      versionCode: code as int?,
      downloadUrl: uri,
      releaseNotes: notes.trim(),
      mirrors: _parseMirrors(data['downloadUrls']),
      packages: List.unmodifiable(packages),
    );
  }

  static List<Uri> _parseMirrors(Object? raw) => raw is List
      ? raw.take(8).whereType<String>().map(httpsUrl).whereType<Uri>().toList()
      : const [];

  static Uri? httpsUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    return uri;
  }

  bool isNewerThan(String installedVersion, String installedBuild) {
    final code = versionCode;
    final installedCode = int.tryParse(installedBuild);
    if (code != null && installedCode != null) return code > installedCode;
    return OtaReleasePicker.compareVersions(versionName, installedVersion) > 0;
  }
}

class OtaReleasePicker {
  static String versionOf(Map<String, dynamic> release) {
    final raw = (release['tag_name'] ?? release['name'] ?? '')
        .toString()
        .trim();
    return raw.replaceFirst(RegExp(r'^[vV]'), '').split('+').first.trim();
  }

  static List<OtaPackage> apkPackages(Map<String, dynamic> release) {
    final assets = release['assets'];
    if (assets is! List) return const [];
    final packages = <String, OtaPackage>{};
    for (final raw in assets.whereType<Map>()) {
      final name = raw['name']?.toString() ?? '';
      final match = RegExp(
        r'^skytide(?:-(arm64-v8a|armeabi-v7a|x86_64|x86))?\.apk$',
        caseSensitive: false,
      ).firstMatch(name);
      final url = OtaRelease.httpsUrl(
        raw['browser_download_url']?.toString() ?? '',
      );
      if (match == null || url == null) continue;
      packages.putIfAbsent(
        name.toLowerCase(),
        () => OtaPackage(
          fileName: name,
          abi: match[1]?.toLowerCase() ?? 'universal',
          downloadUrl: url,
        ),
      );
    }
    return packages.values.toList();
  }

  static List<String> apkUrls(Map<String, dynamic> release) => apkPackages(
    release,
  ).map((package) => package.downloadUrl.toString()).toList();

  static int compareVersions(String a, String b) {
    final aa = a.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final bb = b.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (var i = 0; i < (aa.length > bb.length ? aa.length : bb.length); i++) {
      final x = i < aa.length ? aa[i] : 0;
      final y = i < bb.length ? bb[i] : 0;
      if (x != y) return x.compareTo(y);
    }
    return 0;
  }

  static Map<String, dynamic>? pickLatest(Iterable<dynamic> releases) {
    Map<String, dynamic>? best;
    var bestVersion = '';
    for (final raw in releases) {
      if (raw is! Map) continue;
      final release = Map<String, dynamic>.from(raw);
      if (release['draft'] == true) continue;
      if (release['prerelease'] == true) continue;
      if (apkUrls(release).isEmpty) continue;
      final version = versionOf(release);
      if (version.isEmpty) continue;
      if (best == null || compareVersions(version, bestVersion) > 0) {
        best = release;
        bestVersion = version;
      }
    }
    return best;
  }
}
