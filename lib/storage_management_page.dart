import 'tide_glass_island.dart';
import 'auto_backup_service.dart';
import 'auto_backup_page.dart';
import 'dart:io';
import 'package:flutter/material.dart';

import 'tide_button_feedback.dart';
import 'package:path_provider/path_provider.dart';
import 'full_backup_service.dart';
import 'db.dart';
import 'transfer_progress.dart';
import 'ops.dart';
import 'theme.dart';
import 'ui_components.dart';

class StorageManagementPage extends StatefulWidget {
  const StorageManagementPage({super.key});
  @override
  State<StorageManagementPage> createState() => _StorageManagementPageState();
}

class _StorageManagementPageState extends State<StorageManagementPage> {
  bool _loading = true;
  int _backupBytes = 0;
  int _documents = 0,
      _temporary = 0,
      _database = 0,
      _apk = 0,
      _appData = 0,
      _total = 0;
  List<Map<String, dynamic>> _bots = [];
  final Map<String, int> _chatBytes = {};
  final Set<String> _selected = {};

  Future<int> _size(Directory dir) async {
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final item in dir.list(recursive: true, followLinks: false)) {
      if (item is File) {
        try {
          total += await item.length();
        } catch (_) {}
      }
    }
    return total;
  }

  String _format(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024)
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
  }

  Future<void> _loadAsync() async {
    final docs = await getApplicationDocumentsDirectory();
    final temp = await getTemporaryDirectory();
    final native = await OpsManager().storageInfo();
    try {
      final files = await AutoBackupService.files();
      _backupBytes = files.fold<int>(
        0,
        (n, file) => n + (file['size'] as num).toInt(),
      );
    } catch (_) {
      _backupBytes = 0;
    }
    final values = await Future.wait<dynamic>([
      _size(docs),
      _size(temp),
      DBManager().databaseStorageBytes(),
      DBManager().getAllBots(),
      DBManager().chatStorageByBot(),
    ]);
    if (!mounted) return;
    setState(() {
      _documents = values[0] as int;
      _temporary = values[1] as int;
      _database = values[2] as int;
      _bots = values[3] as List<Map<String, dynamic>>;
      _chatBytes
        ..clear()
        ..addAll(values[4] as Map<String, int>);
      _total = (native['total'] as num?)?.toInt() ?? 0;
      _apk = (native['apk'] as num?)?.toInt() ?? 0;
      _appData =
          (native['data'] as num?)?.toInt() ??
          (_documents + _temporary + _database);
      _loading = false;
    });
  }

  @override
  void initState() {
    super.initState();
    _loadAsync();
  }

  Future<void> _clearCache() async {
    if (TransferProgress.isBusy) return;
    final temp = await getTemporaryDirectory();
    if (await temp.exists()) {
      await for (final item in temp.list(followLinks: false)) {
        try {
          await item.delete(recursive: true);
        } catch (_) {}
      }
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('缓存已清理')));
      _loadAsync();
    }
  }

  Future<void> _deleteSelected() async {
    if (TransferProgress.isBusy) return;
    if (_selected.isEmpty) return;
    for (final id in _selected) {
      await DBManager().clearChatHistory(id);
    }
    if (mounted) {
      setState(_selected.clear);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已清理所选机器人的聊天记录')));
      _loadAsync();
    }
  }

  Future<void> _backupAll() => TransferProgress.guard(() async {
    try {
      final saved = await TransferProgress.run(
        context,
        '正在准备完整备份并选择保存位置…',
        FullBackupService.export,
      );
      if (!saved) return;
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('完整备份已导出')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('备份失败：$error')));
      }
    }
  });

  Future<void> _restoreAll() => TransferProgress.guard(() async {
    final confirmed =
        await TideDialogs.show<bool>(
          context: context,
          builder: (dialogContext) => TideDialogSurface(
            title: const Text('恢复完整备份'),
            content: const Text(
              '恢复会覆盖当前的设置、聊天记录、机器人、记忆和媒体文件，并需要重启应用。新备份包含 MCP 和 HTTP Skill 鉴权信息；旧备份缺失的鉴权信息需重新填写。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('取消'),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: TideTheme.of(context).primary,
                ),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('选择备份文件'),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;
    try {
      final restored = await TransferProgress.run(
        context,
        '正在读取并恢复完整备份…',
        FullBackupService.restore,
      );
      if (!restored) return;
      if (mounted) {
        await TideDialogs.show<void>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => PopScope(
            canPop: false,
            child: TideDialogSurface(
              title: const Text('备份已准备完成'),
              content: const Text('重启后应用备份。若未自动打开，请手动重新打开 SkyTide。'),
              actions: [
                TextButton(
                  onPressed: () async {
                    try {
                      await FullBackupService.restartToApply();
                    } catch (error) {
                      if (mounted)
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('重启失败，请关闭并重新打开应用：$error')),
                        );
                    }
                  },
                  child: const Text('重启并恢复'),
                ),
              ],
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('恢复失败：$error')));
      }
    }
  });
  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final used = _apk + _appData;
    final pct = _total == 0
        ? '—'
        : '${(used / _total * 100).toStringAsFixed(3)}%';
    return TideBackground(
      child: TideIslandScaffold(
        header: tidePageHeader(
          context,
          title: '存储空间',
        ),
        body: (topInset) => _loading
            ? Center(child: CircularProgressIndicator(color: theme.primary))
            : ListView(
                padding: EdgeInsets.fromLTRB(16, topInset + 16, 16, 16),
                children: [
                  FrostCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SkyTide 已用 ${_format(used)}',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: theme.onGlassStrong,
                            fontFamily: 'TideFont',
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '占设备总存储 $pct${_total == 0 ? '（设备总容量不可用）' : ''}',
                          style: TextStyle(
                            color: theme.onGlassWeak,
                            fontFamily: 'TideFont',
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  FrostCard(
                    child: Column(
                      children: [
                        _row(
                          Icons.install_mobile_rounded,
                          '安装包',
                          _format(_apk),
                        ),
                        _row(
                          Icons.data_object_rounded,
                          '应用数据',
                          _format(_appData),
                        ),
                        _row(
                          Icons.storage_rounded,
                          '数据库及日志（已含于应用数据）',
                          _format(_database),
                        ),
                        _row(
                          Icons.backup_outlined,
                          '备份数据',
                          _format(_backupBytes),
                          action: '管理',
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const AutoBackupPage(),
                              ),
                            );
                            if (mounted) await _loadAsync();
                          },
                        ),
                        _row(
                          Icons.cached_rounded,
                          '可清理缓存',
                          _format(_temporary),
                          action: '清理',
                          onTap: _clearCache,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  FrostCard(
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(Icons.backup_outlined),
                          title: const Text(
                            '备份所有数据',
                            style: TextStyle(fontFamily: 'TideFont'),
                          ),
                          subtitle: const Text(
                            '导出设置、聊天记录、机器人、记忆和媒体文件',
                            style: TextStyle(
                              fontFamily: 'TideFont',
                              fontSize: 12,
                            ),
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _backupAll,
                        ).withTidePress,
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.restore_rounded),
                          title: const Text(
                            '恢复所有数据',
                            style: TextStyle(fontFamily: 'TideFont'),
                          ),
                          subtitle: const Text(
                            '导入完整备份并覆盖当前所有数据',
                            style: TextStyle(
                              fontFamily: 'TideFont',
                              fontSize: 12,
                            ),
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _restoreAll,
                        ).withTidePress,
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    '聊天记录管理',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: theme.onGlassStrong,
                      fontFamily: 'TideFont',
                    ),
                  ),
                  const SizedBox(height: 8),
                  FrostCard(
                    child: Column(
                      children: [
                        for (final bot in _bots)
                          CheckboxListTile(
                            value: _selected.contains(bot['id']),
                            onChanged: (v) => setState(() {
                              if (v == true)
                                _selected.add(bot['id'].toString());
                              else
                                _selected.remove(bot['id'].toString());
                            }),
                            title: Text(
                              bot['name']?.toString() ?? '未命名机器人',
                              style: const TextStyle(fontFamily: 'TideFont'),
                            ),
                            subtitle: Text(
                              '聊天记录约 ${_format(_chatBytes[bot['id']?.toString() ?? ''] ?? 0)}',
                              style: const TextStyle(fontFamily: 'TideFont'),
                            ),
                            controlAffinity: ListTileControlAffinity.leading,
                          ),
                        if (_bots.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('暂无机器人', textAlign: TextAlign.start),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _selected.isEmpty ? null : _deleteSelected,
                    icon: const Icon(Icons.delete_outline),
                    label: Text(
                      '清理已选 ${_selected.length} 个机器人的聊天记录',
                      style: const TextStyle(fontFamily: 'TideFont'),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _row(
    IconData icon,
    String title,
    String value, {
    String? action,
    VoidCallback? onTap,
  }) => ListTile(
    leading: Icon(icon),
    title: Text(title, style: const TextStyle(fontFamily: 'TideFont')),
    subtitle: Text(value, style: const TextStyle(fontFamily: 'TideFont')),
    trailing: action == null
        ? null
        : TextButton(
            onPressed: onTap,
            child: Text(action, style: const TextStyle(fontFamily: 'TideFont')),
          ),
  );
}
