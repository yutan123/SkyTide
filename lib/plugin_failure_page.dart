import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'plugin_failure_store.dart';
import 'theme.dart';
import 'tide_glass_island.dart';
import 'ui_components.dart';

String _formatTime(DateTime time) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}

class PluginFailureDialog extends StatefulWidget {
  const PluginFailureDialog({super.key, required this.id, required this.name});

  final String id;
  final String name;

  @override
  State<PluginFailureDialog> createState() => _PluginFailureDialogState();
}

class _PluginFailureDialogState extends State<PluginFailureDialog> {
  final _store = PluginFailureStore.instance;
  late final StreamSubscription<String> _subscription;
  late final Timer _refresh;
  List<PluginFailureSummary>? _records;
  bool _busy = false;
  bool _loadingFailed = false;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _subscription = _store.changes.where((id) => id == widget.id).listen((_) {
      unawaited(_load());
    });
    _refresh = Timer.periodic(const Duration(seconds: 3), (_) {
      if (ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        unawaited(_load());
      }
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _refresh.cancel();
    unawaited(_subscription.cancel());
    super.dispose();
  }

  Future<void> _load() async {
    final revision = ++_revision;
    try {
      final records = await _store.list(widget.id);
      if (!mounted || revision != _revision) return;
      if (!_loadingFailed && listEquals(_records, records)) return;
      setState(() {
        _records = records;
        _loadingFailed = false;
      });
    } catch (_) {
      if (mounted && revision == _revision) {
        setState(() => _loadingFailed = true);
      }
    }
  }

  Future<void> _delete([int? id]) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (id == null) {
        final confirmed = await TideDialogs.show<bool>(
          context: context,
          builder: (context) => TideDialogSurface(
            kind: TideDialogKind.notice,
            title: const Text('删除全部异常记录？'),
            content: const Text('只删除此插件的异常记录，删除后无法恢复。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('删除全部'),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
      }
      await _store.delete(widget.id, recordId: id);
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('删除异常记录失败，请重试')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final records = _records;
    final theme = TideTheme.of(context);
    final errorColor = Theme.of(context).colorScheme.error;
    return TideDialogSurface(
      kind: TideDialogKind.notice,
      maxHeightFactor: .76,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '插件异常日志',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: theme.textStrong,
            ),
          ),
          Text(
            widget.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: theme.textWeak),
          ),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: _loadingFailed
            ? TextButton(onPressed: _load, child: const Text('读取失败，点击重试'))
            : records == null
            ? const Center(heightFactor: 2, child: CircularProgressIndicator())
            : records.isEmpty
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('暂无异常记录'),
              )
            : ListView.separated(
                shrinkWrap: true,
                itemCount: records.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final record = records[index];
                  return Material(
                    color: Colors.transparent,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(_formatTime(record.time)),
                      onTap: _busy
                          ? null
                          : () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => _FailureDetailPage(
                                  pluginId: widget.id,
                                  pluginName: widget.name,
                                  recordId: record.id,
                                ),
                              ),
                            ),
                      trailing: IconButton(
                        tooltip: '删除此记录',
                        onPressed: _busy ? null : () => _delete(record.id),
                        icon: Icon(Icons.delete_outline, color: errorColor),
                      ),
                    ),
                  );
                },
              ),
      ),
      actions: [
        if (records?.isNotEmpty == true)
          TextButton(
            onPressed: _busy ? null : _delete,
            style: TextButton.styleFrom(foregroundColor: errorColor),
            child: const Text('全部删除'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('关闭'),
        ),
      ],
    );
  }
}

class _FailureDetailPage extends StatefulWidget {
  const _FailureDetailPage({
    required this.pluginId,
    required this.pluginName,
    required this.recordId,
  });

  final String pluginId;
  final String pluginName;
  final int recordId;

  @override
  State<_FailureDetailPage> createState() => _FailureDetailPageState();
}

class _FailureDetailPageState extends State<_FailureDetailPage> {
  late final Future<PluginFailure?> _detail = PluginFailureStore.instance
      .detail(widget.pluginId, widget.recordId);

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final heading = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w700,
      color: theme.textStrong,
    );
    return Scaffold(
      backgroundColor: theme.pageBackground,
      body: TideEdgeBackGesture(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Row(
                  children: [
                    TideGlassIsland(
                      circular: true,
                      tooltip: '返回日志列表',
                      onPressed: () => Navigator.of(context).pop(),
                      child: const BackButtonIcon(),
                    ),
                    const SizedBox(width: 10),
                    TideGlassIsland(child: Text('异常详情', style: heading)),
                  ],
                ),
              ),
              Expanded(
                child: FutureBuilder<PluginFailure?>(
                  future: _detail,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const Center(child: Text('读取异常详情失败'));
                    }
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final record = snapshot.data;
                    if (record == null) {
                      return const Center(child: Text('此记录已删除'));
                    }
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                      children: [
                        Text(widget.pluginName, style: heading),
                        Text(_formatTime(record.time)),
                        const SizedBox(height: 24),
                        Text('完整报错', style: heading),
                        const SizedBox(height: 8),
                        SelectableText(record.reason),
                        const SizedBox(height: 24),
                        Text('异常前日志', style: heading),
                        const SizedBox(height: 8),
                        if (record.logs.isEmpty)
                          const Text('异常发生前没有可用的插件日志')
                        else
                          SelectableText(record.logs),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
