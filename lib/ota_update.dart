import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import 'app_navigation.dart';
import 'db.dart';
import 'global_notice.dart';
import 'ota_daily_check.dart';
import 'ota_release.dart';
import 'ota_download_dialog.dart';
import 'plugin_operation.dart';
import 'transfer_progress.dart';

class OtaUpdate {
  static const _otaApi = 'https://skytide.asia/api/OTA';
  static const _releaseApi =
      'https://api.github.com/repos/yutan123/SkyTide/releases';
  static const _releaseApiFallbacks = <String>[
    'https://ghproxy.net/$_releaseApi',
    'https://mirror.ghproxy.com/$_releaseApi',
    'https://gh-proxy.com/$_releaseApi',
  ];

  static final _dailyCheck = OtaDailyCheck();

  static Future<void> checkOncePerDay() async {
    try {
      final db = DBManager();
      await _dailyCheck.run(
        date: DateTime.now().toIso8601String().substring(0, 10),
        readDate: () => db.getKV('ota_checked_date'),
        writeDate: (date) async {
          await db.setKV('ota_checked_date', date);
        },
        probe: _probe,
        onResult: (result) => _present(result, showWhenCurrent: false),
      );
    } catch (error) {
      debugPrint('[ota] check failed: $error');
    }
  }

  static bool _checkingNow = false;

  static Future<void> checkNow(BuildContext context) async {
    if (_checkingNow) return;
    _checkingNow = true;
    final operation = PluginOperation();
    try {
      var download = await OtaDownloadDialog.current();
      if (download?.complete == true) {
        final installed = await PackageInfo.fromPlatform();
        if (!download!.release.isNewerThan(
          installed.version,
          installed.buildNumber,
        )) {
          await OtaDownloadDialog.clearInstalled();
          download = null;
        }
      }
      if (!context.mounted) return;
      if (download != null || OtaDownloadDialog.startingRelease != null) {
        await _showUpdate(
          context,
          OtaDownloadDialog.startingRelease ?? download!.release,
          download,
        );
        return;
      }
      final result = await TransferProgress.run(
        context,
        '正在检测新版本…',
        () => _cancellableProbe(operation),
        operation: operation,
        compact: true,
      );
      operation.check();
      if (!context.mounted) return;
      await _present(result, showWhenCurrent: true, context: context);
    } on PluginOperationCancelled {
      // A cancelled manual check must not show any result or error.
    } catch (error) {
      debugPrint('[ota] check failed: $error');
      if (context.mounted) {
        GlobalNotice.show(_errorMessage(error), color: const Color(0xFFE74C3C));
      }
    } finally {
      operation.dispose();
      _checkingNow = false;
    }
  }

  static Future<(OtaRelease?, PackageInfo)> _cancellableProbe(
    PluginOperation operation,
  ) async {
    operation.check();
    final cancelled = Completer<(OtaRelease?, PackageInfo)>();
    final unlisten = operation.listen(
      () => cancelled.completeError(const PluginOperationCancelled()),
    );
    try {
      return await Future.any([_probe(operation), cancelled.future]);
    } finally {
      unlisten();
    }
  }

  static Future<(OtaRelease?, PackageInfo)> _probe([
    PluginOperation? operation,
  ]) async {
    final release = await _latestRelease(operation);
    operation?.check();
    final installed = await PackageInfo.fromPlatform();
    operation?.check();
    return (release, installed);
  }

  static Future<void> _present(
    (OtaRelease?, PackageInfo) result, {
    required bool showWhenCurrent,
    BuildContext? context,
  }) async {
    final (latest, installed) = result;
    final release = latest?.availableFor(
      installed.version,
      installed.buildNumber,
    );
    if (release == null) {
      if (showWhenCurrent && context != null && context.mounted) {
        GlobalNotice.show(latest == null ? '暂未发布可用更新' : '当前已是最新版本');
      }
      return;
    }
    if (!showWhenCurrent &&
        await DBManager().getKV('ota_ignored_version') == release.versionName) {
      return;
    }
    final target = context ?? appNavigatorKey.currentContext;
    if (target == null || !target.mounted) return;
    if (!showWhenCurrent &&
        (OtaDownloadDialog.startingRelease != null ||
            await OtaDownloadDialog.current() != null))
      return;
    if (!target.mounted) return;
    await _showUpdate(target, release);
  }

  static String _errorMessage(Object error) {
    if (error is SocketException) return '网络连接失败，请检查网络后重试';
    if (error is TimeoutException) return '检查更新超时，请稍后重试';
    if (error is HttpException) {
      if (error.message.contains('404')) return '更新源尚未发布可用版本';
      if (error.message.contains('403')) return '更新源访问受限，请稍后重试';
    }
    if (error is FormatException) return '更新信息格式无效';
    return '检查更新失败，请稍后重试';
  }

  static Future<OtaRelease?> _latestRelease(PluginOperation? operation) async {
    operation?.check();
    final client = http.Client();
    final unlisten = operation?.listen(client.close);
    try {
      final response = await client
          .get(
            Uri.parse(_otaApi),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) {
        throw HttpException('OTA HTTP ${response.statusCode}');
      }
      return OtaRelease.fromManifest(
        jsonDecode(utf8.decode(response.bodyBytes)),
      );
    } catch (error) {
      operation?.check();
      debugPrint('[ota] primary source failed: $error');
    } finally {
      unlisten?.call();
      client.close();
    }
    return _latestGitHubRelease(operation);
  }

  static Future<OtaRelease> _latestGitHubRelease(
    PluginOperation? operation,
  ) async {
    final errors = <String>[];
    for (final endpoint in <String>[_releaseApi, ..._releaseApiFallbacks]) {
      operation?.check();
      final client = http.Client();
      final unlisten = operation?.listen(client.close);
      try {
        final response = await client
            .get(
              Uri.parse(endpoint),
              headers: const {
                'Accept': 'application/vnd.github+json',
                'User-Agent': 'SkyTide',
              },
            )
            .timeout(const Duration(seconds: 12));
        if (response.statusCode < 200 || response.statusCode >= 300) {
          errors.add('$endpoint HTTP ${response.statusCode}');
          continue;
        }
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is! List) {
          errors.add('$endpoint 响应不是 Release 列表');
          continue;
        }
        final picked = OtaReleasePicker.pickLatest(decoded);
        if (picked != null) {
          final packages = OtaReleasePicker.apkPackages(picked);
          final primary =
              OtaPackage.recommend(packages, const []) ?? packages.first;
          return OtaRelease(
            versionName: OtaReleasePicker.versionOf(picked),
            releaseNotes: picked['body']?.toString().trim() ?? '',
            downloadUrl: primary.downloadUrl,
            packages: packages,
          );
        }
        errors.add('$endpoint 未找到可用 Release');
      } on TimeoutException {
        errors.add('$endpoint 超时');
      } on SocketException {
        errors.add('$endpoint 网络不可达');
      } on FormatException {
        errors.add('$endpoint 返回非 JSON 数据');
      } catch (error) {
        errors.add('$endpoint $error');
      } finally {
        unlisten?.call();
        client.close();
      }
    }
    operation?.check();
    throw HttpException('所有更新源均不可用：${errors.join('；')}');
  }

  static Future<void> _showUpdate(
    BuildContext context,
    OtaRelease release, [
    OtaDownloadStatus? download,
  ]) async {
    final ignored = await OtaDownloadDialog.show(context, release, download);
    if (ignored)
      await DBManager().setKV('ota_ignored_version', release.versionName);
  }
}
