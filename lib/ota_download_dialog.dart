import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import 'tide_button_feedback.dart';
import 'package:flutter/services.dart';

import 'ota_release.dart';
import 'ota_route_probe.dart';
import 'theme.dart';
import 'ui_components.dart';

class OtaDownloadStatus {
  OtaDownloadStatus(this.release, this.url, this.state, this.bytes, this.total);

  static OtaDownloadStatus? parse(Map<Object?, Object?>? data) {
    if (data == null) return null;
    final record = jsonDecode(data['record'] as String) as Map<String, dynamic>;
    final release = OtaRelease.fromManifest(record, allowMissingCode: true);
    final url = OtaRelease.httpsUrl(record['selectedUrl'] as String);
    if (release == null || url == null || !release.routes.contains(url)) {
      throw const FormatException('无效的下载任务');
    }
    return OtaDownloadStatus(
      release,
      url,
      data['state'] as String,
      data['bytes'] as int,
      data['total'] as int,
    );
  }

  final OtaRelease release;
  final Uri url;
  final String state;
  final int bytes;
  final int total;
  bool get complete => state == 'complete';
  double? get progress => complete
      ? 1
      : total > 0
      ? (bytes / total).clamp(0.0, 1.0)
      : null;
}

class OtaDownloadDialog extends StatefulWidget {
  const OtaDownloadDialog._(this.release, this.initial, this.pending);
  final OtaRelease release;
  final OtaDownloadStatus? initial;
  final OtaRelease? pending;

  static const _channel = MethodChannel('skytide.native.channel');
  static bool _open = false;
  static OtaRelease? _startingRelease;
  static OtaRelease? get startingRelease => _startingRelease;
  static OtaRouteProbe? _probe;
  static Future<void>? _starting;
  static String? _startError;

  static Future<OtaDownloadStatus?> current() async {
    try {
      return await _read();
    } on MissingPluginException {
      return null;
    } catch (error) {
      debugPrint('[ota] read task failed: ${error.runtimeType}');
      return null;
    }
  }

  static Future<OtaDownloadStatus?> _read() async => OtaDownloadStatus.parse(
    await _channel.invokeMapMethod<Object?, Object?>('otaDownloadStatus'),
  );

  static Future<void> clearInstalled() =>
      _channel.invokeMethod<void>('otaDownloadCancel');

  static Future<bool> show(
    BuildContext context,
    OtaRelease release,
    OtaDownloadStatus? initial,
  ) async {
    if (_open) return false;
    _open = true;
    final pending = startingRelease;
    try {
      return await TideDialogs.show<bool>(
            context: context,
            barrierDismissible: true,
            builder: (_) => OtaDownloadDialog._(release, initial, pending),
          ) ??
          false;
    } finally {
      _open = false;
    }
  }

  static Future<void> _start(OtaRelease release, int? route) {
    if (_starting case final existing?) return existing;
    _startingRelease = release;
    _startError = null;
    final probe = route == null ? OtaRouteProbe() : null;
    _probe = probe;
    return _starting = (() async {
      try {
        final routes = release.routes;
        var index = route;
        if (index == null) {
          index = await probe!.fastest(routes);
          if (!identical(_probe, probe)) return;
        }
        // Some carriers strip Range; allow attempting the primary directly.
        await _channel.invokeMethod<Object?>('otaDownloadStart', {
          'record': jsonEncode({
            ...release.toDownloadRecord(),
            'selectedUrl': routes[index ?? 0].toString(),
          }),
        });
      } catch (_) {
        _startError = '无法开始应用内下载，请重试或使用浏览器下载';
      } finally {
        probe?.close();
        _probe = null;
        _startingRelease = null;
        _starting = null;
      }
    })();
  }

  @override
  State<OtaDownloadDialog> createState() => _OtaDownloadDialogState();
}

class _OtaDownloadDialogState extends State<OtaDownloadDialog> {
  late OtaDownloadStatus? _status = widget.initial;
  late bool _requested;
  OtaRelease? _activeRelease;
  late final List<OtaPackage> _packages = widget.release.choices;
  OtaPackage? _selected;
  List<String> _abis = const [];
  Timer? _timer;
  bool _refreshing = false;
  bool _acting = false;
  String? _error;
  List<Uri> get _routes => _activeRelease!.routes;
  int get _index {
    final index = _routes.indexOf(_status?.url ?? _routes.first);
    return index < 0 ? 0 : index;
  }

  @override
  void initState() {
    super.initState();
    _activeRelease = widget.pending ?? widget.initial?.release;
    _requested = _activeRelease != null;
    if (!_requested) OtaDownloadDialog._startError = null;
    if (!_requested) unawaited(_detectArchitecture());
    _timer = Timer.periodic(const Duration(milliseconds: 650), (_) {
      if (_requested) unawaited(_refresh());
    });
  }

  Future<void> _detectArchitecture() async {
    try {
      final abis = await OtaDownloadDialog._channel.invokeListMethod<String>(
        'otaSupportedAbis',
      );
      if (mounted && abis != null) setState(() => _abis = abis);
    } catch (_) {
      // Older or non-Android hosts still allow manual package selection.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_refreshing || !mounted) return;
    _refreshing = true;
    try {
      final status = await OtaDownloadDialog._read();
      if (mounted) {
        setState(() {
          _status = status;
          if (OtaDownloadDialog._startError case final error?) _error ??= error;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error ??= '无法读取下载进度');
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _download([int? route]) async {
    final selected = _selected;
    final release =
        _activeRelease ??
        (selected == null ? null : widget.release.forPackage(selected));
    if (release == null) return;
    setState(() {
      _activeRelease = release;
      _requested = true;
      _error = null;
    });
    await OtaDownloadDialog._start(release, route);
    if (mounted) {
      setState(() => _error = OtaDownloadDialog._startError);
      await _refresh();
    }
  }

  Future<void> _cancelTask() async {
    final probe = OtaDownloadDialog._probe;
    OtaDownloadDialog._probe = null;
    probe?.close();
    await OtaDownloadDialog._starting;
    await OtaDownloadDialog._channel.invokeMethod<void>('otaDownloadCancel');
  }

  Future<void> _action(
    Future<void> Function() run,
    String failure, {
    bool close = false,
  }) async {
    if (_acting) return;
    setState(() {
      _acting = true;
      _error = null;
    });
    try {
      await run();
      if (mounted && close) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(
          () => _error =
              error is PlatformException && error.code == 'OTA_INSTALL_FAILED'
              ? error.message ?? failure
              : failure,
        );
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _browser() => _action(
    () async {
      const channel = OtaDownloadDialog._channel;
      await channel.invokeMethod<void>('openUpdateInBrowser', {
        'url': _routes[_index].toString(),
      });
      if (_requested) await _cancelTask();
    },
    '无法切换到浏览器下载',
    close: true,
  );

  Future<void> _install() => _action(() async {
    const channel = OtaDownloadDialog._channel;
    final path = await channel.invokeMethod<String>('otaVerifiedApk');
    await channel.invokeMethod<Object?>('installApk', {'path': path});
  }, '无法打开安装界面');

  static String _label(int i) => '线路${'一二三四五六七八'[i]}';

  Widget _packagePicker(TideTheme theme) {
    final recommended = OtaPackage.recommend(_packages, _abis);
    final device = _abis.isEmpty ? null : OtaPackage.abiLabel(_abis.first);
    final hint = device == null
        ? '无法检测您的手机架构，请根据设备情况自行选择安装包。'
        : recommended == null
        ? '检测到您的手机是 $device 架构，暂无对应的推荐安装包，请自行选择。'
        : '由于您的手机是 $device 架构，因此建议下载${recommended.edition}版安装包。'
              '下载其他版本可能无法正常使用部分功能，如检测错误，您也可自行选择安装包下载。';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        const Text('选择安装包', style: TextStyle(fontWeight: FontWeight.w700)),
        for (final package in _packages)
          Semantics(
            selected: identical(_selected, package),
            child: TidePressTarget(
              child: OutlinedButton(
                onPressed: () => setState(() => _selected = package),
                style: OutlinedButton.styleFrom(
                  overlayColor: Colors.transparent,
                  foregroundColor: theme.textStrong,
                  backgroundColor: identical(_selected, package)
                      ? theme.primary.withValues(alpha: .14)
                      : Colors.transparent,
                  side: BorderSide(
                    color: identical(_selected, package)
                        ? theme.primary
                        : theme.textWeak.withValues(alpha: .35),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(child: Text(package.fileName)),
                    if (identical(recommended, package))
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          '推荐',
                          style: TextStyle(color: theme.primary),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        Text(hint, style: TextStyle(color: theme.textWeak, fontSize: 12)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final starting = OtaDownloadDialog.startingRelease != null;
    final status = _status;
    final complete = status?.complete == true && !starting;
    final failed = !starting && (status == null || status.state == 'failed');
    final progress = starting ? null : status?.progress;
    final detail = starting
        ? '正在准备下载线路…'
        : failed
        ? '下载未完成，可重试或更换线路'
        : status?.state == 'paused'
        ? '已暂停，等待网络恢复'
        : status?.state == 'pending'
        ? '等待下载'
        : complete
        ? '下载完成'
        : '正在下载';

    return TideDialogSurface(
      kind: TideDialogKind.notice,
      maxHeightFactor: .88,
      title: Row(
        children: [
          Expanded(
            child: Text(
              '发现新版本 ${widget.release.versionName}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            tooltip: _requested ? '取消下载' : '关闭',
            onPressed: _acting
                ? null
                : () {
                    if (!_requested) {
                      Navigator.of(context).pop();
                    } else {
                      unawaited(
                        _action(_cancelTask, '取消下载失败，请重试', close: true),
                      );
                    }
                  },
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    widget.release.releaseNotes.isEmpty
                        ? '有新的 SkyTide 版本可用。'
                        : widget.release.releaseNotes,
                    style: TextStyle(color: theme.textWeak),
                  ),
                  if (!_requested)
                    _packagePicker(theme)
                  else if (_activeRelease case final active?)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text('安装包：${active.choices.first.fileName}'),
                    ),
                ],
              ),
            ),
          ),
          if (_requested) ...[
            const SizedBox(height: 16),
            LinearProgressIndicator(value: failed ? 0 : progress),
            const SizedBox(height: 6),
            Text(
              progress == null
                  ? detail
                  : '$detail · ${(progress * 100).floor()}%',
            ),
            if (_error case final error?)
              Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            Row(
              children: [
                if (_routes.length > 1)
                  PopupMenuButton<int>(
                    enabled: !starting && !_acting,
                    tooltip: '更换线路',
                    onSelected: (value) {
                      if (value != _index || failed)
                        unawaited(_download(value));
                    },
                    itemBuilder: (_) => [
                      for (var i = 0; i < _routes.length; i++)
                        CheckedPopupMenuItem(
                          value: i,
                          checked: i == _index,
                          child: Text(_label(i)),
                        ),
                    ],
                    child: TidePressTarget(
                      enabled: !starting && !_acting,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text('${_label(_index)} ▾'),
                      ),
                    ),
                  ),
                const Spacer(),
                if (failed)
                  TextButton(
                    onPressed: _acting ? null : () => _download(_index),
                    child: const Text('重试'),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TideDialogs.glassButton(
                  _requested ? (complete ? '安装更新' : '后台下载') : '忽略此版本',
                  color: theme.buttonSecondary,
                  textColor: theme.textStrong,
                  onTap: () {
                    if (_acting) return;
                    if (complete) {
                      unawaited(_install());
                    } else {
                      Navigator.of(context).pop(!_requested);
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: !_requested && _selected == null
                    ? Semantics(
                        button: true,
                        enabled: false,
                        label: '去下载',
                        child: ExcludeSemantics(
                          child: IgnorePointer(
                            child: TideDialogs.glassButton(
                              '去下载',
                              color: theme.buttonSecondary,
                              textColor: theme.textWeak,
                              onTap: () {},
                            ),
                          ),
                        ),
                      )
                    : TideDialogs.glassButton(
                        _requested ? '浏览器下载' : '去下载',
                        onTap: () {
                          if (_acting || starting) return;
                          unawaited(_requested ? _browser() : _download());
                        },
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
