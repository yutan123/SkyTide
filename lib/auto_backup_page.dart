import 'tide_glass_island.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'auto_backup_service.dart';
import 'db.dart';
import 'theme.dart';
import 'ui_components.dart';

String backupSize(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).toStringAsFixed(1)} KB'
    : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

class AutoBackupPage extends StatefulWidget {
  const AutoBackupPage({super.key});
  @override
  State<AutoBackupPage> createState() => _AutoBackupPageState();
}

class _AutoBackupPageState extends State<AutoBackupPage>
    with WidgetsBindingObserver {
  Map<String, dynamic>? _config;
  List<Map<String, dynamic>> _files = [];
  bool _busy = false;
  String? _error;
  String? _lastError;
  final _daysController = TextEditingController();
  final _keepController = TextEditingController();
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _daysController.dispose();
    _keepController.dispose();
    super.dispose();
  }

  void _syncNumberControllers(Map<String, dynamic> config) {
    final days = '${config['days'] ?? 2}';
    final keep = '${config['keep'] ?? 3}';
    if (_daysController.text != days) _daysController.text = days;
    if (_keepController.text != keep) _keepController.text = keep;
  }

  Future<void> _saveNumber(String key, TextEditingController controller) async {
    final value = int.tryParse(controller.text.trim());
    final max = key == 'days' ? 3650 : 1000;
    if (value == null || value < 1 || value > max) {
      if (mounted) {
        setState(
          () => _error = key == 'days'
              ? '备份间隔请输入 1 到 3650 之间的天数'
              : '最多保留请输入 1 到 1000 之间的文件数',
        );
        _syncNumberControllers(_config!);
      }
      return;
    }
    await _change(key, value);
  }

  Widget _numberField({
    required String key,
    required TextEditingController controller,
    required String suffix,
  }) {
    return SizedBox(
      width: 132,
      child: TextField(
        controller: controller,
        enabled: !_busy,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        textAlign: TextAlign.right,
        decoration: InputDecoration(
          suffixText: suffix,
          isDense: true,
          border: const UnderlineInputBorder(),
        ),
        onSubmitted: (_) => _saveNumber(key, controller),
        onTapOutside: (_) {
          FocusScope.of(context).unfocus();
          _saveNumber(key, controller);
        },
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) _load();
  }

  Future<void> _load() async {
    try {
      final config = await AutoBackupService.config();
      final files = await AutoBackupService.files();
      final error = await DBManager().getKV('auto_backup_error');
      if (mounted)
        setState(() {
          _config = config;
          _syncNumberControllers(config);
          _files = files;
          _lastError = error;
          _error = null;
        });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _change(String key, dynamic value) => _perform(() async {
    final next = {..._config!, key: value};
    await AutoBackupService.save(next);
  });
  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final config = _config;
    final total = _files.fold<int>(0, (n, f) => n + (f['size'] as num).toInt());
    return TideBackground(
      child: TideIslandScaffold(
        header: tidePageHeader(
          context,
          title: '备份管理',
        ),
        body: (topInset) => config == null
            ? Center(
                child: _error == null
                    ? CircularProgressIndicator(color: theme.primary)
                    : TextButton(
                        onPressed: _load,
                        child: Text('$_error\n点击重试'),
                      ),
              )
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(16, topInset + 16, 16, 16),
                  children: [
                    FrostCard(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_files.length} 个自动备份 · ${backupSize(total)}',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: theme.onGlassStrong,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              AutoBackupService.location,
                              style: TextStyle(color: theme.onGlassWeak),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '仅统计自动备份，手动导出的备份不参与管理。',
                              style: TextStyle(color: theme.onGlassWeak),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FrostCard(
                      child: Column(
                        children: [
                          SwitchListTile.adaptive(
                            title: const Text('自动备份'),
                            subtitle: const Text(
                              '开启后先等待一个备份间隔，再执行第一次自动备份。系统限制时可能延后。',
                            ),
                            value: config['enabled'] == true,
                            onChanged: _busy
                                ? null
                                : (v) => _change('enabled', v),
                          ),
                          ListTile(
                            title: const Text('备份间隔'),
                            trailing: _numberField(
                              key: 'days',
                              controller: _daysController,
                              suffix: '天',
                            ),
                          ),
                          ListTile(
                            title: const Text('最多保留'),
                            trailing: _numberField(
                              key: 'keep',
                              controller: _keepController,
                              suffix: '个文件',
                            ),
                          ),
                          const Padding(
                            padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                            child: Text(
                              '同一天只保留最新的一份，超出上限时自动删除最旧的自动备份。手动导出不受影响。',
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    FrostCard(
                      child: Column(
                        children: [
                          const ListTile(
                            title: Text('备份内容'),
                            subtitle: Text(
                              '机器人基础资料始终保留，保证各类数据的归属。内置模型、缓存和运行日志不备份。媒体文件仅包含所选数据引用的文件；取消媒体后仅保存文字与记录。',
                            ),
                          ),
                          for (final entry in backupChoices.entries)
                            CheckboxListTile.adaptive(
                              title: Text(entry.value),
                              value: (config['selected'] as List).contains(
                                entry.key,
                              ),
                              activeColor: theme.primary,
                              onChanged: _busy
                                  ? null
                                  : (v) {
                                      final selected = List<String>.from(
                                        config['selected'] as List,
                                      );
                                      if (v == true) {
                                        selected.add(entry.key);
                                      } else {
                                        selected.remove(entry.key);
                                      }
                                      if (selected.isEmpty) {
                                        setState(() => _error = '请至少保留一项备份内容');
                                        return;
                                      }
                                      _change('selected', selected);
                                    },
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: theme.primary,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _busy
                          ? null
                          : () => _perform(() async {
                              if (!await AutoBackupService.run(force: true)) {
                                throw StateError('正在处理其他备份，请稍后重试');
                              }
                            }),
                      icon: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.backup_outlined),
                      label: Text(_busy ? '正在处理…' : '立即执行自动备份'),
                    ),
                    if (_error != null || (_lastError?.isNotEmpty ?? false))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          _error ?? '上次自动备份失败：$_lastError',
                          style: TextStyle(color: theme.onGlassStrong),
                        ),
                      ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('备份文件'),
                    ),
                    if (_files.isEmpty)
                      const FrostCard(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child: Text('暂无自动备份'),
                        ),
                      ),
                    for (final file in _files)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: FrostCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ListTile(
                                title: Text(file['name'] as String),
                                subtitle: Text(
                                  '${backupSize((file['size'] as num).toInt())}\n${AutoBackupService.location}',
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                child: Text(
                                  ((jsonDecode(file['contents'] as String)
                                              as List)
                                          .isEmpty)
                                      ? '备份内容见压缩包内 backup_manifest.json'
                                      : (jsonDecode(file['contents'] as String)
                                                as List)
                                            .join('、'),
                                ),
                              ),
                              OverflowBar(
                                children: [
                                  TextButton(
                                    onPressed: _busy
                                        ? null
                                        : () => _perform(
                                            () => AutoBackupService.open(
                                              file['uri'] as String,
                                            ),
                                          ),
                                    child: const Text('查看文件'),
                                  ),
                                  TextButton(
                                    onPressed: _busy
                                        ? null
                                        : () async {
                                            final confirmed =
                                                await showTideDialog<bool>(
                                                  context: context,
                                                  builder: (ctx) =>
                                                      TideDialogSurface(
                                                        title: const Text(
                                                          '删除备份',
                                                        ),
                                                        content: const Text(
                                                          '删除这个自动备份文件？此操作不会删除当前应用数据。',
                                                        ),
                                                        actions: [
                                                          TextButton(
                                                            onPressed: () =>
                                                                Navigator.pop(
                                                                  ctx,
                                                                  false,
                                                                ),
                                                            child: const Text(
                                                              '取消',
                                                            ),
                                                          ),
                                                          TextButton(
                                                            onPressed: () =>
                                                                Navigator.pop(
                                                                  ctx,
                                                                  true,
                                                                ),
                                                            child: const Text(
                                                              '删除',
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                );
                                            if (confirmed == true)
                                              await _perform(
                                                () => AutoBackupService.delete(
                                                  file['uri'] as String,
                                                ),
                                              );
                                          },
                                    child: const Text('删除'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        '恢复时使用数据管理中的“恢复所有数据”。恢复会覆盖当前数据；未选入备份的内容不会恢复。',
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
