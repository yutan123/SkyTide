import 'tide_appearance_surface.dart';
import 'plugin_market.dart';
import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import 'tide_button_feedback.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter/scheduler.dart';
import 'package:path/path.dart' as p;
import 'package:package_info_plus/package_info_plus.dart';
import 'plugin_market_version.dart';

import 'db.dart';
import 'glass_motion_repaint.dart';
import 'plugin_contract.dart';
import 'plugin_conflicts.dart';
import 'plugin_package_files.dart';
import 'plugin_launch_spec.dart';
import 'plugin_config_dialog.dart';
import 'plugin_config_resources.dart';
import 'plugin_config_ui.dart';
import 'plugin_service.dart';
import 'plugin_failure_page.dart';
import 'plugin_failure_store.dart';
import 'plugin_device_access.dart';
import 'plugin_operation.dart';
import 'transfer_progress.dart';
import 'plugin_system.dart';
import 'plugin_ui_page.dart';
import 'theme.dart';
import 'wallpaper_readability.dart';
import 'tide_glass_island.dart';
import 'ui_components.dart';

class PluginManagerPage extends StatefulWidget {
  const PluginManagerPage({super.key});
  @override
  State<PluginManagerPage> createState() => _PluginManagerPageState();
}

class _PluginManagerPageState extends State<PluginManagerPage> {
  var _tab = 0;
  var _tabsCollapsed = false;
  final _tabRecoil = TideButtonRecoil();
  var _tabsOpenedManually = false;
  bool? _pendingTabsCollapsed;
  var _tabLayoutQueued = false;
  var _loading = true;
  var _busy = false;
  PluginOperation? _operation;
  StreamSubscription<String>? _runtimeChanges;
  StreamSubscription<String>? _failureChanges;
  Timer? _failurePoll;
  Set<String> _failureIds = {};
  int _failureRevision = 0;

  @override
  void dispose() {
    _tabRecoil.dispose();
    unawaited(_runtimeChanges?.cancel());
    unawaited(_failureChanges?.cancel());
    _failurePoll?.cancel();
    PluginMarket.instance.removeListener(_marketChanged);
    _marketScrollController.dispose();
    _marketSearchController.dispose();
    _marketSearchFocus.dispose();
    _marketSearchRecoil.dispose();
    _operation?.cancel();
    _cleanTemp();
    super.dispose();
  }

  String? _error;
  List<Map<String, dynamic>> _plugins = [];
  final _packages = <String, TidePluginPackage>{};

  @override
  void initState() {
    super.initState();
    _runtimeChanges = PluginService.instance.runtimeChanges.listen((id) {
      if (mounted && _plugins.any((row) => row['id'] == id)) setState(() {});
    });
    _failureChanges = PluginFailureStore.instance.changes.listen((_) {
      unawaited(_refreshFailureIds());
    });
    // A background Flutter engine writes to the same DB, not this stream.
    _failurePoll = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_tab == 0 &&
          ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_refreshFailureIds());
      }
    });
    unawaited(_refreshFailureIds());
    _syncMarketOrder();
    _marketScrollController.addListener(_queueMarketScrollCheck);
    _reload();
    PluginMarket.instance.addListener(_marketChanged);
    unawaited(PluginMarket.instance.refresh());
  }

  Future<void> _refreshFailureIds() async {
    final revision = ++_failureRevision;
    try {
      final ids = await PluginFailureStore.instance.pluginIds();
      if (!mounted || revision != _failureRevision) return;
      if (ids.length != _failureIds.length || !ids.containsAll(_failureIds)) {
        setState(() => _failureIds = ids);
      }
    } catch (_) {
      // Diagnostics must not prevent the regular plugin list from loading.
    }
  }

  Future<void> _showFailureLogs(String id, String name) async {
    await TideDialogs.show<void>(
      context: context,
      builder: (_) => PluginFailureDialog(id: id, name: name),
    );
    if (mounted) await _refreshFailureIds();
  }

  String _query = '';
  static const _marketPageSize = 20;
  static const _searchPageSize = 10;
  bool get _searching => _query.trim().isNotEmpty;
  var _searchPage = 0;
  var _marketSearchCollapsed = false;
  final _marketScrollController = ScrollController(keepScrollOffset: false);
  final _marketSearchController = TextEditingController();
  final _marketSearchFocus = FocusNode();
  final _marketSearchRecoil = TideButtonRecoil();
  final _marketOrder = <String>[];
  int _marketVisibleCount = _marketPageSize;
  int _marketGeneration = 0;
  bool _marketLoadingMore = false;
  bool _marketScrollCheckQueued = false;

  // Keep a single randomized order for the browsing session. Index refreshes
  // update metadata without reshuffling pages that the user has already seen.
  void _syncMarketOrder({bool reshuffle = false}) {
    final ids = PluginMarket.instance.plugins.map((p) => p.id).toSet();
    if (reshuffle) _marketOrder.clear();
    _marketOrder.removeWhere((id) => !ids.contains(id));
    final known = _marketOrder.toSet();
    final added = ids.where((id) => !known.contains(id)).toList()..shuffle();
    _marketOrder.addAll(added);
    if (added.isNotEmpty || reshuffle) {
      PluginMarket.instance.warmIcons(_filteredMarketEntries, limit: 24);
    }
  }

  List<MarketPlugin> get _filteredMarketEntries {
    final plugins = PluginMarket.instance.plugins;
    final query = _query.trim().toLowerCase();
    if (query.isNotEmpty) {
      // The published index defines the stable order for search results.
      return plugins
          .where(
            (plugin) => '${plugin.name} ${plugin.author} ${plugin.description}'
                .toLowerCase()
                .contains(query),
          )
          .toList();
    }
    final byId = {for (final plugin in plugins) plugin.id: plugin};
    return [
      for (final id in _marketOrder)
        if (byId[id] case final plugin?) plugin,
    ];
  }

  int _searchPageCount(int count) =>
      (count + _searchPageSize - 1) ~/ _searchPageSize;

  void _showSearchPage(int page) {
    if (page == _searchPage) return;
    _marketSearchFocus.unfocus();
    setState(() {
      _searchPage = page;
      PluginMarket.instance.warmIcons(
        _filteredMarketEntries.skip((page + 1) * _searchPageSize),
        limit: _searchPageSize,
      );
      _marketSearchCollapsed = false;
      if (_marketScrollController.hasClients) {
        _marketScrollController.jumpTo(0);
      }
    });
  }

  bool _onMarketSearchScroll(ScrollUpdateNotification notice) {
    if (notice.depth != 0 ||
        notice.metrics.axisDirection != AxisDirection.down ||
        notice.metrics.outOfRange ||
        SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks) {
      return false;
    }
    final delta = notice.scrollDelta ?? 0;
    final atTop = notice.metrics.extentBefore <= 1;
    final userScrolling =
        _marketScrollController.hasClients &&
        _marketScrollController.position.userScrollDirection !=
            ScrollDirection.idle;
    // Ignore programmatic jumps (typing and pagination), and don't change
    // direction when an overscroll bounce crosses back into the list.
    if (!atTop && (delta == 0 || !userScrolling)) return false;
    final collapsed = !atTop && delta > 0;
    if (collapsed != _marketSearchCollapsed) {
      if (collapsed) _marketSearchFocus.unfocus();
      setState(() => _marketSearchCollapsed = collapsed);
    }
    return false;
  }

  void _resetMarketPages({bool reshuffle = false}) {
    _marketGeneration++;
    _searchPage = 0;
    _marketLoadingMore = false;
    _marketVisibleCount = _marketPageSize;
    _syncMarketOrder(reshuffle: reshuffle);
    if (_marketScrollController.hasClients) {
      _marketScrollController.jumpTo(0);
    }
  }

  void _selectTab(int index) {
    if (_tab == index) return;
    TideHaptics.selection();
    setState(() {
      if (index == 1) _resetMarketPages(reshuffle: true);
      _tab = index;
      _tabsCollapsed = false;
      _marketSearchCollapsed = false;
      _tabsOpenedManually = false;
      _pendingTabsCollapsed = null;
    });
  }

  bool _onTabScroll(Notification notice) {
    final position = switch (notice) {
      ScrollUpdateNotification(:final metrics, :final depth) => (
        metrics,
        depth,
      ),
      ScrollMetricsNotification(:final metrics, :final depth) => (
        metrics,
        depth,
      ),
      _ => null,
    };
    if (position == null) return false;
    final (metrics, depth) = position;
    if (depth != 0 || metrics.axisDirection != AxisDirection.down) return false;
    // Changing header height can update the viewport without scrolling it.
    // Keep a manually opened switcher until the list actually moves again.
    if (notice is ScrollUpdateNotification && (notice.scrollDelta ?? 0) != 0) {
      _tabsOpenedManually = false;
    }
    _pendingTabsCollapsed =
        !_tabsOpenedManually && metrics.pixels - metrics.minScrollExtent > 1;
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      _updateTabLayout();
    } else if (!_tabLayoutQueued) {
      _tabLayoutQueued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _tabLayoutQueued = false;
        if (mounted) _updateTabLayout();
      });
    }
    return false;
  }

  void _updateTabLayout() {
    final collapsed = _pendingTabsCollapsed;
    _pendingTabsCollapsed = null;
    if (collapsed != null && collapsed != _tabsCollapsed) {
      setState(() => _tabsCollapsed = collapsed);
    }
  }

  void _checkMarketScroll() {
    if (!mounted ||
        _tab != 1 ||
        _searching ||
        _marketLoadingMore ||
        !_marketScrollController.hasClients ||
        _marketScrollController.position.extentAfter > 240 ||
        _marketVisibleCount >= _filteredMarketEntries.length)
      return;
    PluginMarket.instance.warmIcons(
      _filteredMarketEntries.skip(_marketVisibleCount),
      limit: _marketPageSize,
    );
    final generation = _marketGeneration;
    setState(() => _marketLoadingMore = true);
    // Render the loading footer before revealing the next local index batch.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _marketGeneration) return;
      setState(() {
        _marketVisibleCount += _marketPageSize;
        _marketLoadingMore = false;
      });
    });
  }

  void _queueMarketScrollCheck() {
    if (_marketScrollCheckQueued) return;
    _marketScrollCheckQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _marketScrollCheckQueued = false;
      if (mounted) _checkMarketScroll();
    });
  }

  String? _pendingReadmeId;
  MarketPlugin? _pendingMarketDetails;
  final _readmes = <String, File>{};
  String? _downloadingId;
  int _downloaded = 0, _downloadTotal = 0;

  void _marketChanged() {
    if (!mounted) return;
    setState(() {
      _syncMarketOrder();
      if (_searching) {
        final pages = _searchPageCount(_filteredMarketEntries.length);
        _searchPage = pages == 0 ? 0 : _searchPage.clamp(0, pages - 1);
      }
    });
  }

  MarketPlugin? _marketUpdate(Map<String, dynamic> row) {
    if (PluginContract.isBuiltIn(row['id'] as String)) return null;
    for (final plugin in PluginMarket.instance.plugins) {
      if (plugin.id == row['id'] &&
          plugin.newerThan(row['version'].toString())) {
        return plugin;
      }
    }
    return null;
  }

  Future<void> _refreshAll() async {
    if (_tab == 1) setState(() => _resetMarketPages(reshuffle: true));
    await PluginMarket.instance.refresh();
    await _reload();
  }

  bool _confirmingMarketDownload = false;
  Future<void> _downloadMarket(
    MarketPlugin plugin, {
    required bool update,
  }) async {
    if (!mounted || _busy || _confirmingMarketDownload) return;
    final minimum = plugin.minSkyTideVersion;
    if (minimum != null) {
      _confirmingMarketDownload = true;
      try {
        String? current;
        try {
          current = (await PackageInfo.fromPlatform()).version;
        } catch (_) {
          // An unreadable version does not prevent the user from proceeding.
        }
        if (!mounted) return;
        if (!PluginMarketVersion.meetsMinimum(current ?? '', minimum)) {
          final confirmed = await showTideDialog<bool>(
            context: context,
            builder: (ctx) {
              final theme = TideTheme.of(ctx);
              return TideDialogSurface(
                kind: TideDialogKind.confirm,
                title: const Text('下载兼容性提示'),
                content: Text(
                  '当前插件最低支持版本为 $minimum。\n'
                  '当前 SkyTide 版本为 ${current?.isNotEmpty == true ? current : '未知'}。\n'
                  '下载后可能会出现不支持的情况，确认下载吗？',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: WallpaperText(
                      '取消',
                      style: TextStyle(color: theme.textWeak),
                      secondary: true,
                    ),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: theme.primary,
                    ),
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('继续下载'),
                  ),
                ],
              );
            },
          );
          if (confirmed != true) return;
        }
      } finally {
        _confirmingMarketDownload = false;
      }
    }
    await _operate(
      () => _installMarket(plugin),
      cancellable: true,
      label: update ? '正在下载并更新插件…' : '正在下载插件…',
    );
  }

  Future<void> _installMarket(MarketPlugin plugin) async {
    final row = _plugins.where((r) => r['id'] == plugin.id).firstOrNull;
    if (row != null && _marketUpdate(row) == null) return;
    final temporary = await Directory.systemTemp.createTemp('tide-market-');
    _tempDirs.add(temporary);
    if (mounted)
      setState(() {
        _downloadingId = plugin.id;
        _downloaded = 0;
        _downloadTotal = 0;
      });
    try {
      final file = await PluginMarket.instance.download(
        plugin,
        temporary,
        _operation!,
        (received, total) {
          if (mounted)
            setState(() {
              _downloaded = received;
              _downloadTotal = total;
            });
        },
      );
      _operation!.check();
      var installedLaunchAnimation = false;
      if (row == null) {
        installedLaunchAnimation = await PluginSystem.instance.installZip(
          file.path,
          operation: _operation,
          marketSource: plugin.sourceRecord,
        );
      } else {
        await PluginService.instance.updateZip(
          plugin.id,
          file.path,
          operation: _operation,
          marketSource: plugin.sourceRecord,
        );
      }
      if (row == null) {
        if (installedLaunchAnimation && mounted) _noticeLaunchInstalled();
        _pendingReadmeId = plugin.id;
      } else {
        _pendingMarketDetails = plugin;
      }
    } finally {
      if (mounted) setState(() => _downloadingId = null);
      await _cleanTemp();
    }
  }

  Future<void> _reload() async {
    try {
      await PluginService.instance.initialize();
      final rows = await PluginSystem.instance.list(includeBuiltIn: true);
      final packs = <String, TidePluginPackage>{};
      for (final row in rows) {
        try {
          packs[row['id'] as String] = await PluginSystem.instance.packageFor(
            row,
          );
        } catch (_) {
          /* Damaged packages can still be removed. */
        }
      }
      final readmes = <String, File>{};
      for (final entry in packs.entries) {
        if (PluginContract.isBuiltIn(entry.key)) continue;
        await for (final entity in entry.value.directory.list(
          followLinks: false,
        )) {
          if (entity is File &&
              p.basename(entity.path).toLowerCase() == 'readme.md') {
            readmes[entry.key] = entity;
            break;
          }
        }
      }
      if (!mounted) return;
      setState(() {
        final installed = <Map<String, dynamic>>[];
        final builtIns = <Map<String, dynamic>>[];
        for (final row in rows) {
          (PluginContract.isBuiltIn(row['id'] as String) ? builtIns : installed)
              .add(row);
        }
        if (_loading) {
          _plugins = [
            ...installed.where((row) => row['enabled'] == 1),
            ...installed.where((row) => row['enabled'] != 1),
            ...builtIns,
          ];
        } else {
          // Keep card positions stable until the page is opened again.
          final remaining = {for (final row in installed) row['id']: row};
          _plugins = [
            for (final previous in _plugins)
              if (remaining.remove(previous['id']) case final row?) row,
            ...remaining.values,
            ...builtIns,
          ];
        }
        _readmes
          ..clear()
          ..addAll(readmes);
        _packages
          ..clear()
          ..addAll(packs);
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = error.toString();
        });
    }
  }

  void _notice(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _operate(
    Future<void> Function() action, {
    bool cancellable = false,
    String label = '正在处理插件…',
  }) async {
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    final operation = cancellable ? PluginOperation() : null;
    _operation = operation;
    operation?.startDeadline();
    try {
      await TransferProgress.run(
        context,
        label,
        () async {
          operation?.check();
          await action();
        },
        operation: operation,
        compact: true,
      );
    } catch (error) {
      if (mounted) {
        if (error is PluginConflictException) {
          await TideDialogs.show<void>(
            context: context,
            builder: (dialogContext) => TideDialogSurface(
              kind: TideDialogKind.notice,
              title: const Text('插件冲突'),
              maxHeightFactor: .65,
              content: SingleChildScrollView(
                child: Text('请先停用以下冲突插件：\n\n${error.conflicts.join('\n\n')}'),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('知道了'),
                ),
              ],
            ),
          );
        } else if (operation?.cancelled == true &&
            error is! PluginUpdateRecoveryFailure) {
          try {
            operation?.check();
          } catch (reason) {
            _notice('$reason');
          }
        } else {
          _notice('操作失败：$error');
        }
      }
    } finally {
      operation?.dispose();
      _operation = null;
      await _reload();
      if (mounted) setState(() => _busy = false);
      final id = _pendingReadmeId;
      _pendingReadmeId = null;
      final updatedPlugin = _pendingMarketDetails;
      _pendingMarketDetails = null;
      if (mounted && updatedPlugin != null) {
        await _marketDetails(updatedPlugin, showChangelog: true);
      } else if (mounted && id != null && _readmes.containsKey(id)) {
        await _showReadme(id);
      }
    }
  }

  Future<String?> _pickZip() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['zip'],
      withData: false,
    );
    if (picked == null || picked.files.isEmpty) return null;
    final item = picked.files.single;
    if (item.path != null) return item.path;
    if (item.bytes != null) {
      final tmp = await Directory.systemTemp.createTemp('tide-plugin-');
      _tempDirs.add(tmp);
      final path = p.join(tmp.path, 'package.zip');
      await File(path).writeAsBytes(item.bytes!);
      return path;
    }
    throw const FormatException('无法读取插件文件');
  }

  final _tempDirs = <Directory>[];

  Future<void> _cleanTemp() async {
    for (final dir in _tempDirs.toList()) {
      try {
        await dir.delete(recursive: true);
        _tempDirs.remove(dir);
      } catch (_) {}
    }
  }

  void _noticeLaunchInstalled() => _notice('启动动画插件已安装，启用后将于下次启动时应用');

  Future<void> _setEnabled(TidePluginPackage pack, bool enabled) async {
    await PluginService.instance.setEnabled(
      pack.id,
      enabled,
      operation: _operation,
    );
    if (mounted) TideHaptics.selection();
    if (mounted && pluginLaunchDeclaration(pack.manifest) != null) {
      _notice(enabled ? '启动动画已启用，重新打开应用后生效' : '启动动画插件已停用，下次启动时生效');
    }
  }

  Future<void> _install() async {
    try {
      final path = await _pickZip();
      if (path == null || !mounted) return;
      final launch = await PluginSystem.instance.installZip(
        path,
        operation: _operation,
      );
      if (launch && mounted) _noticeLaunchInstalled();
    } finally {
      await _cleanTemp();
    }
  }

  Future<void> _update(Map<String, dynamic> row) async {
    try {
      final path = await _pickZip();
      if (path == null || !mounted) return;
      _operation?.check();
      final id = row['id'] as String;
      await PluginService.instance.updateZip(id, path, operation: _operation);
    } finally {
      await _cleanTemp();
    }
  }

  Future<void> _remove(Map<String, dynamic> row) async {
    final theme = TideTheme.of(context);
    final confirmed = await TideDialogs.show<bool>(
      context: context,
      builder: (dialogContext) => TideDialogSurface(
        kind: TideDialogKind.confirm,
        backgroundColor: Colors.transparent,
        contentPadding: EdgeInsets.zero,
        child: TideDialogs.glassContent(
          context: dialogContext,
          maxWidth: 0.84,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF3B30).withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.delete_outline_rounded,
                    color: Color(0xFFFF3B30),
                    size: 21,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: WallpaperText(
                    '删除插件',
                    style: TextStyle(
                      color: theme.textStrong,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'TideFont',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            WallpaperText(
              '确定卸载“${row['name']}”？其文件、配置和私有数据都会被删除。',
              style: TextStyle(
                color: theme.textWeak,
                height: 1.5,
                fontSize: 13,
                fontFamily: 'TideFont',
              ),
              secondary: true,
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: WallpaperText(
                    '取消',
                    style: TextStyle(color: theme.textWeak),
                    secondary: true,
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFF3B30),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    minimumSize: const Size(0, 42),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('删除'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (confirmed == true && mounted) {
      await _operate(() async {
        await PluginService.instance.delete(row['id'] as String);
        await PluginMarket.instance.clearSource(row['id'] as String);
      });
    }
  }

  Future<void> _settings(TidePluginPackage pack) async {
    try {
      final schema = pack.manifest['config'] as Map?;
      if (schema == null || (schema['properties'] as Map).isEmpty) {
        _notice('此插件没有配置项');
        return;
      }
      final values = await PluginSystem.instance.loadConfig(pack.id);
      if (!mounted) return;
      final result = await TideDialogs.show<Map<String, dynamic>>(
        context: context,
        builder: (_) => PluginConfigDialog(
          title: '${pack.name} 设置',
          schema: schema,
          values: values,
          onTest: PluginConfigUi.ui(schema)['testAction'] is String
              ? (draft) => PluginService.instance.uiAction(
                  pack.id,
                  PluginConfigUi.ui(schema)['testAction'] as String,
                  draft,
                )
              : null,
          importFile:
              (pack.manifest['permissions'] as List? ?? []).contains('files')
              ? (source) => PluginConfigResources.importFile(pack.id, source)
              : null,
          loadDirectories:
              (pack.manifest['permissions'] as List? ?? []).contains('files')
              ? () => PluginConfigResources.directories(pack.id)
              : null,
          createDirectory:
              (pack.manifest['permissions'] as List? ?? []).contains('files')
              ? (name) => PluginConfigResources.createDirectory(pack.id, name)
              : null,
        ),
      );
      if (result != null && mounted)
        await _operate(
          () => PluginService.instance.saveConfig(pack.id, result),
        );
    } catch (error) {
      if (mounted) _notice('设置失败：$error');
    }
  }

  Future<void> _selectBots(TidePluginPackage pack) async {
    try {
      final bots = await DBManager().queryBots();
      final disabled = await PluginService.instance.disabledBots(pack.id);
      if (!mounted) return;
      final saved = await TideDialogs.show<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, refresh) => TideDialogSurface(
            kind: TideDialogKind.choice,
            title: const Text('选择启用的机器人'),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('默认对全部机器人启用，取消勾选可单独停用。新建机器人默认启用。'),
                    for (final bot in bots)
                      CheckboxListTile(
                        title: Text(bot['name']?.toString() ?? '机器人'),
                        value: !disabled.contains(bot['id'].toString()),
                        onChanged: (value) => refresh(() {
                          final id = bot['id'].toString();
                          if (value == true) {
                            disabled.remove(id);
                          } else {
                            disabled.add(id);
                          }
                        }),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('保存'),
              ),
            ],
          ),
        ),
      );
      if (saved != true) return;
      await PluginService.instance.setDisabledBots(pack.id, disabled);
      if (mounted) _notice('机器人启用范围已保存');
    } catch (error) {
      if (mounted) _notice('保存失败：$error');
    }
  }

  Widget _pluginIcon(TidePluginPackage? pack, {double size = 44}) {
    final theme = TideTheme.of(context);
    final icon = pack?.manifest['icon'] as String?;
    final fallback = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            theme.primary.withValues(alpha: .18),
            theme.primary.withValues(alpha: .06),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Icon(Icons.power_rounded, size: size * .5, color: theme.primary),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .28),
      child: icon == null || pack == null
          ? fallback
          : Image.file(
              File(p.join(pack.directory.path, icon)),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => fallback,
            ),
    );
  }

  String _author(Map<String, dynamic> row) {
    final author = row['author']?.toString().trim() ?? '';
    return author.isEmpty ? '未知作者' : author;
  }

  Future<void> _devicePermissions(TidePluginPackage pack) async {
    try {
      final keys = PluginDeviceAccess.declared(pack.manifest);
      final current = await PluginDeviceAccess.granted(pack.id);
      final draft = <String>{};
      for (final key in keys) {
        if (current.contains(key) && await PluginDeviceAccess.available(key)) {
          draft.add(key);
        }
      }
      if (!mounted) return;
      final saved = await TideDialogs.show<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, refresh) => TideDialogSurface(
            kind: TideDialogKind.form,
            title: const Text('系统权限'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final key in keys)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      activeThumbColor: TideTheme.of(ctx).primary,
                      title: Text(PluginDeviceAccess.labels[key]!),
                      value: draft.contains(key),
                      onChanged: (value) => refresh(() {
                        if (value) {
                          draft.add(key);
                        } else {
                          draft.remove(key);
                        }
                      }),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('保存'),
              ),
            ],
          ),
        ),
      );
      if (saved != true || !mounted) return;
      await _operate(() async {
        final grants = <String>{};
        for (final key in draft) {
          if (await PluginDeviceAccess.authorize(key)) grants.add(key);
        }
        await PluginDeviceAccess.save(pack.id, grants);
        await PluginDeviceAccess.revoke(pack.id, grants);
        if (mounted && grants.length != draft.length)
          _notice('部分权限未获 Android 授权');
      });
    } catch (error) {
      if (mounted) _notice('保存权限失败：$error');
    }
  }

  static const _detailDialogMaxHeightFactor = 0.78;

  Future<void> _details(Map<String, dynamic> row) => TideDialogs.show<void>(
    context: context,
    builder: (dialogContext) {
      final theme = TideTheme.of(dialogContext);
      final pack = _packages[row['id']];
      final error = PluginService.instance.errors[row['id']];
      return TideDialogSurface(
        kind: TideDialogKind.notice,
        maxHeightFactor: _detailDialogMaxHeightFactor,
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        title: Row(
          children: [
            _pluginIcon(pack, size: 52),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  WallpaperText(
                    row['name']?.toString() ?? row['id'].toString(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: theme.textStrong,
                    ),
                  ),
                  const SizedBox(height: 5),
                  WallpaperText(
                    '${_author(row)} · v${row['version']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: theme.textWeak),
                    secondary: true,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '关闭详情',
              onPressed: () => Navigator.pop(dialogContext),
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if ((row['description']?.toString().trim() ?? '').isNotEmpty) ...[
                WallpaperText(
                  '插件介绍',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: theme.textWeak,
                  ),
                  secondary: true,
                ),
                const SizedBox(height: 9),
                SelectableText(
                  row['description'].toString().trim(),
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.65,
                    color: theme.textStrong,
                  ),
                ),
                const SizedBox(height: 20),
              ],
              SelectableText(
                'ID  ${row['id']}',
                style: TextStyle(fontSize: 12, color: theme.textWeak),
              ),
              const SizedBox(height: 8),
              WallpaperText(
                pack == null
                    ? '插件文件不可用'
                    : row['enabled'] == 1
                    ? '已启用'
                    : '未启用',
                style: TextStyle(fontSize: 12, color: theme.textWeak),
                secondary: true,
              ),
              if (pack != null &&
                  !PluginContract.isBuiltIn(row['id'] as String)) ...[
                const SizedBox(height: 8),
                WallpaperText(
                  '工具 ${(pack.manifest['tools'] as List? ?? []).length} 个',
                  style: TextStyle(fontSize: 12, color: theme.textWeak),
                  secondary: true,
                ),
                for (final entry in {
                  '网络域名': 'networkOrigins',
                  '连接端点': 'networkEndpoints',
                }.entries)
                  if ((pack.manifest[entry.value] as List? ?? [])
                      .isNotEmpty) ...[
                    const SizedBox(height: 8),
                    SelectableText(
                      '${entry.key}  ${(pack.manifest[entry.value] as List).join(' · ')}',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: theme.textWeak,
                      ),
                    ),
                  ],
                if ((pack.manifest['permissions'] as List? ?? [])
                    .isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SelectableText(
                    '权限  ${(pack.manifest['permissions'] as List).join(' · ')}',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: theme.textWeak,
                    ),
                  ),
                ],
              ],
              if (error != null) ...[
                const SizedBox(height: 16),
                SelectableText(
                  error,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );

  Future<void> _showReadme(String id) async {
    try {
      final file = _readmes[id];
      if (file == null) return;
      if (await file.length() > 2 * 1024 * 1024) {
        if (mounted) _notice('自述文件过大，无法预览');
        return;
      }
      final pack = _packages[id];
      if (pack == null) return;
      final bytes = await PluginPackageFiles(
        pack.directory,
      ).read(p.basename(file.path), maxBytes: 2 * 1024 * 1024);
      final text = utf8.decode(bytes, allowMalformed: true);
      if (mounted) {
        await _textDialog(pack.name, text, markdown: true);
      }
    } catch (error) {
      if (mounted) _notice('读取自述文件失败：$error');
    }
  }

  Future<void> _textDialog(
    String title,
    String text, {
    double? maxHeightFactor,
    bool markdown = false,
  }) => TideDialogs.show<void>(
    context: context,
    builder: (ctx) => TideDialogSurface(
      kind: TideDialogKind.notice,
      maxHeightFactor: maxHeightFactor,
      title: maxHeightFactor == null
          ? Align(alignment: Alignment.centerLeft, child: Text(title))
          : Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: markdown
              ? _readmeBody(ctx, text)
              : SelectableText(
                  text,
                  style: const TextStyle(fontSize: 14, height: 1.6),
                ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('关闭'),
        ),
      ],
    ),
  );

  Widget _readmeBody(BuildContext context, String text) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final body = theme.textTheme.bodyMedium?.copyWith(height: 1.6);
    return MarkdownBody(
      data: text,
      selectable: true,
      // README previews are local. Keep image descriptions without fetching URLs.
      imageBuilder: (_, title, alt) => Text(alt ?? title ?? ''),
      styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
        p: body,
        blockSpacing: 12,
        code: (body ?? const TextStyle()).copyWith(
          fontFamily: 'monospace',
          fontSize: 13,
          color: colors.onSurfaceVariant,
          backgroundColor: colors.surfaceContainerHighest,
        ),
        blockquote: body?.copyWith(color: colors.onSurfaceVariant),
        codeblockDecoration: BoxDecoration(
          color: colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        tableHead: body?.copyWith(fontWeight: FontWeight.w600),
        tableBody: body,
        tableColumnWidth: const FixedColumnWidth(144),
        tableBorder: TableBorder.all(color: colors.outlineVariant),
        tableCellsPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 8,
        ),
        tableHeadCellsDecoration: BoxDecoration(
          color: colors.surfaceContainerHigh,
        ),
      ),
    );
  }

  Widget _marketIcon(MarketPlugin plugin, Color color) {
    final url = plugin.iconUrl;
    if (url == null) {
      return Icon(Icons.extension_rounded, color: color, size: 21);
    }
    return _MarketIcon(
      key: ValueKey(url),
      url: url,
      routes: PluginMarket.iconRoutes(plugin),
      color: color,
    );
  }

  Future<void> _marketDetails(
    MarketPlugin plugin, {
    bool showChangelog = false,
  }) => _textDialog(
    plugin.name,
    [
      '作者：${plugin.author} · 版本：${plugin.version}',
      if (plugin.minSkyTideVersion case final minimum?)
        '需要 SkyTide $minimum 或以上',
      if (plugin.description.trim().isNotEmpty) plugin.description.trim(),
      if (showChangelog) 'ID：${plugin.id}',
      if (showChangelog && plugin.changelog.trim().isNotEmpty)
        '更新说明\n${plugin.changelog.trim()}',
    ].join('\n\n'),
    maxHeightFactor: _detailDialogMaxHeightFactor,
  );

  Widget _action(
    IconData icon,
    String tooltip,
    VoidCallback? onPressed, {
    bool destructive = false,
  }) {
    final theme = TideTheme.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        foregroundColor: destructive
            ? Theme.of(context).colorScheme.error.withValues(alpha: .8)
            : theme.textWeak,
        disabledForegroundColor: theme.textFaint,
      ),
      icon: Icon(icon, size: 19),
    );
  }

  Color _pluginCardSurface(TideTheme theme) => theme.hasGlobalBackground
      ? theme.surface.withValues(
          alpha: theme.surface.a * (theme.isDark ? .66 : .72),
        )
      : theme.surface;

  Widget _card(Map<String, dynamic> row) {
    final theme = TideTheme.of(context);
    final id = row['id'] as String;
    final builtIn = PluginContract.isBuiltIn(id);
    final pack = _packages[id];
    final update = _marketUpdate(row);
    final enabled = row['enabled'] == 1;
    final error = PluginService.instance.errors[id];
    final description = row['description']?.toString().trim() ?? '';
    return TideDecoratedCard(
      key: ValueKey(id),
      decoration: BoxDecoration(
        color: _pluginCardSurface(theme),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: theme.primary.withValues(alpha: .45),
          width: .7,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: theme.isDark ? .08 : .025),
            blurRadius: 18,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: TideInkButton(
          scaleAmount: TidePressScale.card,
          onTap: () => _details(row),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 8, 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: _pluginIcon(pack),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            WallpaperText(
                              row['name']?.toString() ?? id,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: theme.textStrong,
                              ),
                            ),
                            if (description.isNotEmpty) ...[
                              const SizedBox(height: 5),
                              WallpaperText(
                                description,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.4,
                                  color: theme.textWeak,
                                ),
                                secondary: true,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Semantics(
                        label: builtIn ? '机器人平台编辑工具' : '启用插件',
                        toggled: enabled,
                        button: true,
                        child: Tooltip(
                          message: builtIn
                              ? enabled
                                    ? '停用机器人工具'
                                    : '启用机器人工具'
                              : enabled
                              ? '停用插件'
                              : '启用插件',
                          child: TideInkButton(
                            borderRadius: BorderRadius.circular(20),
                            scaleAmount: TidePressScale.compact,
                            haptic: true,
                            onTap: _busy || pack == null
                                ? null
                                : () => _operate(
                                    () => _setEnabled(pack, !enabled),
                                    cancellable: !enabled,
                                    label: enabled ? '正在关闭插件…' : '正在启用插件…',
                                  ),
                            child: SizedBox(
                              width: 48,
                              height: 44,
                              child: Center(
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  width: 38,
                                  height: 23,
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    color: enabled
                                        ? theme.primary
                                        : theme.surfaceVariant,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: AnimatedAlign(
                                    duration: const Duration(milliseconds: 200),
                                    curve: Curves.easeOutCubic,
                                    alignment: enabled
                                        ? Alignment.centerRight
                                        : Alignment.centerLeft,
                                    child: Container(
                                      width: 17,
                                      height: 17,
                                      decoration: BoxDecoration(
                                        color: _busy || pack == null
                                            ? theme.textFaint
                                            : enabled
                                            ? Colors.white
                                            : theme.textWeak,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_failureIds.contains(id)) const SizedBox(height: 4),
                Row(
                  children: [
                    SizedBox(
                      width: 56,
                      child: _failureIds.contains(id)
                          ? Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.only(left: 6),
                                child: _failureButton(
                                  id,
                                  row['name']?.toString() ?? id,
                                ),
                              ),
                            )
                          : null,
                    ),
                    Expanded(
                      child: Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text.rich(
                            TextSpan(
                              text: '${_author(row)} · 版本:',
                              children: [
                                TextSpan(
                                  text: '${row['version']}',
                                  style: update == null
                                      ? null
                                      : const TextStyle(
                                          decoration:
                                              TextDecoration.lineThrough,
                                        ),
                                ),
                                if (update != null) ...[
                                  const TextSpan(text: ' → '),
                                  WidgetSpan(
                                    alignment: PlaceholderAlignment.middle,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _updateHighlight,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        update.version,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: _updateForeground,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            style: TextStyle(
                              fontSize: 11,
                              color: theme.onGlassWeak,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (update != null) _marketUpdateButton(update),
                    if (Platform.isAndroid &&
                        pack != null &&
                        PluginDeviceAccess.declared(pack.manifest).isNotEmpty)
                      SizedBox(
                        height: 32,
                        width: 48,
                        child: _action(
                          Icons.shield_outlined,
                          '系统权限',
                          _busy ? null : () => _devicePermissions(pack),
                        ),
                      ),
                    // Keep the standard action row height without exposing an update button.
                    if (builtIn)
                      const SizedBox(width: 48, height: 32)
                    else
                      SizedBox(
                        height: 32,
                        width: 48,
                        child: _action(
                          Icons.upgrade_rounded,
                          '从本地 ZIP 更新',
                          _busy
                              ? null
                              : () => _operate(
                                  () => _update(row),
                                  cancellable: true,
                                  label: '正在更新插件…',
                                ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const SizedBox(width: 56),
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: error != null || pack == null
                            ? Theme.of(context).colorScheme.error
                            : enabled
                            ? theme.primary
                            : theme.textFaint,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: WallpaperText(
                        error != null
                            ? '运行异常'
                            : pack == null
                            ? '文件不可用'
                            : enabled
                            ? '已启用'
                            : '未启用',
                        style: TextStyle(
                          fontSize: 10,
                          color: theme.textWeak,
                        ),
                        secondary: true,
                      ),
                    ),
                    if (_readmes.containsKey(id))
                      _action(
                        Icons.menu_book_rounded,
                        '查看自述文件',
                        _busy ? null : () => _showReadme(id),
                      ),
                    if (pack != null && !builtIn)
                      _action(
                        Icons.group_outlined,
                        '选择启用的机器人',
                        _busy ? null : () => _selectBots(pack),
                      ),
                    if (pack != null &&
                        ((pack.manifest['config'] as Map?)?['properties']
                                    as Map? ??
                                {})
                            .isNotEmpty)
                      _action(
                        Icons.tune_rounded,
                        '插件设置',
                        _busy ? null : () => _settings(pack),
                      ),
                    if (pack?.hasUi == true)
                      _action(
                        Icons.open_in_new_rounded,
                        '打开插件',
                        _busy
                            ? null
                            : () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => PluginUiPage(package: pack!),
                                ),
                              ),
                      ),
                    // Match the space normally occupied by scope and uninstall actions.
                    if (builtIn)
                      const SizedBox(width: 80, height: 40)
                    else
                      _action(
                        Icons.delete_outline_rounded,
                        '卸载插件',
                        _busy ? null : () => _remove(row),
                        destructive: true,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const _updateHighlight = Color(0xFFFFD76A);
  static const _updateForeground = Color(0xFF624400);

  Widget _failureButton(String id, String name) {
    final colors = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: '插件异常日志',
      style: IconButton.styleFrom(
        fixedSize: const Size.square(36),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
      ),
      onPressed: () => _showFailureLogs(id, name),
      icon: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(color: colors.error, shape: BoxShape.circle),
        child: Icon(
          Icons.report_gmailerrorred_rounded,
          size: 15,
          color: colors.onError,
        ),
      ),
    );
  }

  Widget _marketUpdateButton(MarketPlugin plugin) => IconButton.filled(
    tooltip: '在线更新插件',
    style: IconButton.styleFrom(
      backgroundColor: _updateHighlight,
      foregroundColor: _updateForeground,
      minimumSize: const Size.square(32),
      padding: EdgeInsets.zero,
    ),
    onPressed: _busy ? null : () => _downloadMarket(plugin, update: true),
    icon: const Icon(Icons.system_update_alt_rounded, size: 19),
  );

  Widget _marketSearch(TideTheme theme, PluginMarket market) {
    final expanded = TideGlassIsland(
      child: Builder(
        builder: (context) {
          final ink = wallpaperRoleColor(context, theme.textStrong);
          final hint = wallpaperRoleColor(
            context,
            theme.textWeak,
            secondary: true,
          );
          return Row(
            children: [
              Icon(Icons.search_rounded, size: 21, color: hint),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const ValueKey('plugin-market-search'),
                  controller: _marketSearchController,
                  focusNode: _marketSearchFocus,
                  textInputAction: TextInputAction.search,
                  style: TextStyle(fontSize: 14, color: ink),
                  onChanged: (value) => setState(() {
                    _query = value;
                    _resetMarketPages();
                  }),
                  decoration: InputDecoration(
                    hintText: '搜索插件、作者',
                    hintStyle: TextStyle(color: hint),
                    isDense: true,
                    filled: false,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
              if (_query.isNotEmpty)
                IconButton(
                  tooltip: '清空搜索',
                  onPressed: () => setState(() {
                    _marketSearchController.clear();
                    _query = '';
                    _resetMarketPages();
                  }),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              IconButton(
                tooltip: '刷新插件市场',
                onPressed: market.loading ? null : _refreshAll,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
            ],
          );
        },
      ),
    );
    final compact = TideGlassIsland(
      circular: true,
      recoil: _marketSearchRecoil,
      tooltip: '展开插件搜索',
      onPressed: () => setState(() => _marketSearchCollapsed = false),
      child: Icon(
        Icons.search_rounded,
        size: 22,
        color: _searching ? theme.primary : theme.textStrong,
      ),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(end: _marketSearchCollapsed ? 1.0 : 0.0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      builder: (_, collapse, _) {
        _marketSearchRecoil.trackReturn(
          collapse,
          returning: _marketSearchCollapsed,
        );
        return SizedBox(
          height: TideGlassIsland.size,
          child: Stack(
            alignment: AlignmentDirectional.centerEnd,
            children: [
              if (collapse < 1)
                IgnorePointer(
                  ignoring: _marketSearchCollapsed,
                  child: ExcludeFocus(
                    excluding: _marketSearchCollapsed,
                    child: ExcludeSemantics(
                      excluding: _marketSearchCollapsed,
                      child: Opacity(
                        opacity: 1 - collapse,
                        child: Transform.scale(
                          alignment: AlignmentDirectional.centerEnd,
                          scaleX: 1 - .8 * collapse,
                          child: expanded,
                        ),
                      ),
                    ),
                  ),
                ),
              if (collapse > 0)
                IgnorePointer(
                  ignoring: !_marketSearchCollapsed,
                  child: ExcludeFocus(
                    excluding: !_marketSearchCollapsed,
                    child: ExcludeSemantics(
                      excluding: !_marketSearchCollapsed,
                      child: Opacity(opacity: collapse, child: compact),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _marketPagination(TideTheme theme, int pages) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Center(
        child: SizedBox(
          key: const ValueKey('plugin-market-pagination'),
          width: pages * 48.0,
          height: 48,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemExtent: 48,
            itemCount: pages,
            itemBuilder: (_, index) {
              final selected = index == _searchPage;
              return Semantics(
                selected: selected,
                child: Tooltip(
                  message: '第 ${index + 1} 页',
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: TideGlassIsland(
                      circular: true,
                      accent: selected ? theme.primary : null,
                      onPressed: () => _showSearchPage(index),
                      child: Text(
                        '${index + 1}',
                        style: TextStyle(
                          color: selected ? theme.primary : theme.textStrong,
                          fontWeight: selected
                              ? FontWeight.bold
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    ),
  );

  Widget _marketBody(double topInset) {
    final market = PluginMarket.instance;
    final theme = TideTheme.of(context);
    final allEntries = _filteredMarketEntries;
    final pages = _searching ? _searchPageCount(allEntries.length) : 0;
    final entries =
        (_searching
                ? allEntries
                      .skip(_searchPage * _searchPageSize)
                      .take(_searchPageSize)
                : allEntries.take(_marketVisibleCount))
            .toList();
    final hasMore = !_searching && entries.length < allEntries.length;
    if (!_searching) _queueMarketScrollCheck();
    final search = _marketSearch(theme, market);
    return Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<ScrollUpdateNotification>(
          onNotification: _onMarketSearchScroll,
          child: _marketResults(
            theme,
            market,
            topInset,
            entries,
            hasMore,
            pages,
          ),
        ),
        PositionedDirectional(
          top: topInset + 8,
          start: 16,
          end: 16,
          child: theme.useLiquidGlass
              ? GlassMotionRepaint(
                  motion: _marketScrollController,
                  child: search,
                )
              : search,
        ),
      ],
    );
  }

  Widget _marketResults(
    TideTheme theme,
    PluginMarket market,
    double topInset,
    List<MarketPlugin> entries,
    bool hasMore,
    int pages,
  ) {
    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            edgeOffset: topInset + TideGlassIsland.size + 16,
            onRefresh: _refreshAll,
            child: ListView.separated(
              key: const ValueKey('plugin-market-results'),
              controller: _marketScrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                16,
                topInset + TideGlassIsland.size + 24,
                16,
                28,
              ),
              itemCount: entries.isEmpty
                  ? 1
                  : entries.length + (hasMore ? 1 : 0),
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (_, index) {
                if (entries.isEmpty)
                  return Padding(
                    padding: const EdgeInsets.only(top: 80),
                    child: Center(
                      child: Column(
                        children: [
                          Icon(
                            Icons.storefront_outlined,
                            size: 44,
                            color: theme.textFaint,
                          ),
                          const SizedBox(height: 14),
                          WallpaperText(
                            market.loading && !market.hasIndex
                                ? '正在加载插件市场…'
                                : market.error != null && !market.hasIndex
                                ? '暂时无法获取插件市场'
                                : _searching
                                ? '没有找到匹配的插件'
                                : '暂无上架插件',
                            style: TextStyle(color: theme.textWeak),
                            secondary: true,
                          ),
                          if (!market.loading &&
                              market.error != null &&
                              !market.hasIndex)
                            TextButton(
                              onPressed: _refreshAll,
                              child: const Text('重新加载'),
                            ),
                        ],
                      ),
                    ),
                  );
                if (hasMore && index == entries.length) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: theme.primary,
                        ),
                      ),
                    ),
                  );
                }
                final plugin = entries[index];
                final installed = _plugins
                    .where((r) => r['id'] == plugin.id)
                    .firstOrNull;
                final downloading = _downloadingId == plugin.id;
                return TideDecoratedCard(
                  decoration: BoxDecoration(
                    color: _pluginCardSurface(theme),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Material(
                    type: MaterialType.transparency,
                    child: TideInkButton(
                      scaleAmount: TidePressScale.card,
                      onTap: () => _marketDetails(plugin),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: theme.primary.withValues(alpha: .10),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: _marketIcon(plugin, theme.primary),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      WallpaperText(
                                        plugin.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: theme.textStrong,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      WallpaperText(
                                        '${plugin.author} · 版本:${plugin.version}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: theme.textWeak,
                                        ),
                                        secondary: true,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (plugin.description.trim().isNotEmpty) ...[
                              const SizedBox(height: 8),
                              WallpaperText(
                                plugin.description.trim(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.45,
                                  color: theme.textWeak,
                                ),
                                secondary: true,
                              ),
                            ],
                            const SizedBox(height: 14),
                            if (downloading)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: LinearProgressIndicator(
                                  value: _downloadTotal > 0
                                      ? (_downloaded / _downloadTotal)
                                            .clamp(0, 1)
                                            .toDouble()
                                      : null,
                                  color: theme.primary,
                                ),
                              ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: theme.primary,
                                  foregroundColor: Colors.white,
                                  minimumSize: const Size(76, 34),
                                  visualDensity: VisualDensity.standard,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  textStyle: const TextStyle(fontSize: 12),
                                ),
                                onPressed: _busy || installed != null
                                    ? null
                                    : () => _downloadMarket(
                                        plugin,
                                        update: false,
                                      ),
                                icon: Icon(
                                  installed == null
                                      ? Icons.download_rounded
                                      : Icons.check_rounded,
                                  size: 16,
                                ),
                                label: Text(installed == null ? '下载' : '已安装'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        if (pages > 1) _marketPagination(theme, pages),
      ],
    );
  }

  Widget _tabs() {
    final theme = TideTheme.of(context);
    final updateCount = _plugins
        .where((row) => _marketUpdate(row) != null)
        .length;
    final trackFill = theme.surfaceVariant.withValues(alpha: .65);
    final thumbFill = theme.surface.withValues(alpha: 1);
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: trackFill,
        borderRadius: BorderRadius.circular(17),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final palette = WallpaperPalette.maybeOf(context);
          final trackInk =
              palette?.onFill(trackFill).weak ??
              wallpaperForeground(
                theme.textWeak,
                Color.alphaBlend(trackFill, theme.pageBackground),
              );
          final thumbInk = wallpaperForeground(theme.textStrong, thumbFill);
          final thumbIcon = wallpaperForeground(theme.primary, thumbFill);
          return TweenAnimationBuilder<double>(
            tween: Tween(end: _tab.toDouble()),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            builder: (context, position, _) => Stack(
              children: [
                Align(
                  alignment: Alignment(position * 2 - 1, 0),
                  child: Container(
                    width: constraints.maxWidth / 2,
                    decoration: BoxDecoration(
                      color: thumbFill,
                      borderRadius: BorderRadius.circular(13),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: .06),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
                Row(
                  children: List.generate(2, (index) {
                    final selected = _tab == index;
                    // Use the ink for the moving thumb only while it covers this label.
                    final onThumb = (position - index).abs() < .5;
                    return Expanded(
                      child: Semantics(
                        selected: selected,
                        button: true,
                        child: Material(
                          color: Colors.transparent,
                          child: TideInkButton(
                            borderRadius: BorderRadius.circular(13),
                            scaleAmount: TidePressScale.row,
                            onTap: () => _selectTab(index),
                            child: Center(
                              child: DefaultTextStyle(
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: onThumb ? thumbInk : trackInk,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      index == 0
                                          ? Icons.widgets_outlined
                                          : Icons.storefront_outlined,
                                      size: 17,
                                      color: onThumb ? thumbIcon : trackInk,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(index == 0 ? '插件列表' : '插件市场'),
                                    if (index == 0 && updateCount > 0) ...[
                                      const SizedBox(width: 5),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFFD76A),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Text(
                                          '$updateCount',
                                          style: const TextStyle(
                                            fontSize: 10,
                                            color: Color(0xFF624400),
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    return TideBackground(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: _tabsCollapsed ? 1.0 : 0.0),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: _tabs(),
        builder: (_, collapse, tabs) {
          _tabRecoil.trackReturn(collapse, returning: _tabsCollapsed);
          return _buildPage(theme, collapse, tabs!);
        },
      ),
    );
  }

  Widget _buildPage(TideTheme theme, double collapse, Widget expandedTabs) {
    final tabHeight = 64 * (1 - collapse);
    final tabs = collapse == 1
        ? const PreferredSize(
            preferredSize: Size.zero,
            child: SizedBox.shrink(),
          )
        : PreferredSize(
            preferredSize: Size.fromHeight(tabHeight),
            child: SizedBox(
              height: tabHeight,
              child: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  minHeight: 64,
                  maxHeight: 64,
                  child: IgnorePointer(
                    ignoring: _tabsCollapsed,
                    child: ExcludeFocus(
                      excluding: _tabsCollapsed,
                      child: ExcludeSemantics(
                        excluding: _tabsCollapsed,
                        child: Opacity(
                          opacity: 1 - collapse,
                          child: Transform.scale(
                            alignment: AlignmentDirectional.centerEnd,
                            scaleX: 1 - .70 * collapse,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(20, 2, 20, 14),
                              child: expandedTabs,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
    final Widget? compact = collapse == 0
        ? null
        : IgnorePointer(
            ignoring: !_tabsCollapsed,
            child: ExcludeFocus(
              excluding: !_tabsCollapsed,
              child: Opacity(
                opacity: collapse,
                child: Semantics(
                  value: _tab == 0 ? '插件列表' : '插件市场',
                  child: TideGlassIsland(
                    circular: true,
                    tooltip: '展开插件切换',
                    recoil: _tabRecoil,
                    onPressed: () => setState(() {
                      _tabsOpenedManually = true;
                      _pendingTabsCollapsed = null;
                      _tabsCollapsed = false;
                    }),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < 2; i++) ...[
                          if (i != 0) const SizedBox(width: 5),
                          Container(
                            key: ValueKey('plugin-tab-dot-$i'),
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _tab == i
                                  ? theme.primary
                                  : Colors.grey.shade500,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
    final floating = !theme.usesMessagingLayout;
    return TideIslandScaffold(
      scrollIdentity: _tab,
      header: floating
          ? TideGlassIslandHeader(
              title: '插件',
              toolbarHeight: kToolbarHeight,
              onBack: () => Navigator.maybePop(context),
              trailing: compact,
              pinTrailing: true,
              bottom: tabs,
            )
          : AppBar(
              title: const Text('插件'),
              backgroundColor: Colors.transparent,
              scrolledUnderElevation: 0,
              actions: compact == null
                  ? null
                  : [
                      Padding(
                        padding: const EdgeInsets.only(right: 16),
                        child: compact,
                      ),
                    ],
              bottom: tabs,
            ),
      body: (topInset) => NotificationListener<Notification>(
        onNotification: _onTabScroll,
        child: SizedBox.expand(
          child: _tab == 1
              ? _marketBody(topInset)
              : _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(
                  child: TextButton(
                    onPressed: _reload,
                    child: Text('加载失败，点击重试：$_error'),
                  ),
                )
              : Column(
                  children: [
                    Expanded(
                      child: _plugins.isEmpty
                          ? const Center(child: Text('暂无已安装插件'))
                          : RefreshIndicator(
                              onRefresh: _refreshAll,
                              child: ListView.separated(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: EdgeInsets.fromLTRB(
                                  16,
                                  topInset + 12,
                                  16,
                                  96,
                                ),
                                itemCount: _plugins.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 12),
                                itemBuilder: (_, index) =>
                                    _card(_plugins[index]),
                              ),
                            ),
                    ),
                  ],
                ),
        ),
      ),
      floatingActionButton: _tab == 0
          ? TidePressTarget(
              enabled: !_busy,
              scaleAmount: TidePressScale.compact,
              child: FloatingActionButton(
                onPressed: _busy
                    ? null
                    : () {
                        TideHaptics.tap();
                        _operate(_install, cancellable: true, label: '正在安装插件…');
                      },
                tooltip: '导入插件 ZIP',
                child: const Icon(Icons.add_rounded),
              ),
            )
          : null,
    );
  }
}

class _MarketIcon extends StatefulWidget {
  const _MarketIcon({
    super.key,
    required this.url,
    required this.routes,
    required this.color,
  });

  final Uri url;
  final List<Uri> routes;
  final Color color;

  @override
  State<_MarketIcon> createState() => _MarketIconState();
}

class _MarketIconState extends State<_MarketIcon> {
  final _cache = PluginMarket.instance.icons;
  late Future<Uint8List?> _download;
  Timer? _retry;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final future = _cache.get(widget.url, widget.routes);
    _download = future;
    future.then((bytes) {
      if (!mounted ||
          !identical(_download, future) ||
          bytes != null ||
          _attempt >= 3)
        return;
      _attempt++;
      _retry = Timer(Duration(seconds: 11 * _attempt), () {
        if (mounted) setState(_load);
      });
    });
  }

  @override
  void didUpdateWidget(covariant _MarketIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _retry?.cancel();
      _attempt = 0;
      _load();
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(
      Icons.extension_rounded,
      color: widget.color,
      size: 21,
    );
    return FutureBuilder(
      future: _download,
      initialData: _cache.peek(widget.url),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) return fallback;
        return ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: Image.memory(
            bytes,
            fit: BoxFit.cover,
            cacheWidth: 128,
            errorBuilder: (_, _, _) => fallback,
          ),
        );
      },
    );
  }
}
