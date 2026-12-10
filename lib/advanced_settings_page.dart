import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_log_service.dart';
import 'db.dart';
import 'device_capability_service.dart';
import 'global_notice.dart';
import 'log_session_detail_page.dart';
import 'theme.dart';
import 'tide_button_feedback.dart';
import 'tide_glass_island.dart';
import 'tide_settings_group.dart';
import 'ui_components.dart';

class AdvancedSettingsPage extends StatefulWidget {
  const AdvancedSettingsPage({super.key});

  @override
  State<AdvancedSettingsPage> createState() => _AdvancedSettingsPageState();
}

class _AdvancedSettingsPageState extends State<AdvancedSettingsPage> {
  bool _imageCompression = true;
  bool _audioCompression = true;
  bool _videoCompression = true;
  bool _haptics = false;
  bool _extraContext = false;
  String? _boundContextBotName;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await TideHaptics.load();
    final prefs = await SharedPreferences.getInstance();
    final db = DBManager();
    final id = await DeviceCapabilityService.instance.boundBot(
      DeviceCapabilityService.contextFeature,
    );
    String? boundContextBotName;
    if (id != null && id.isNotEmpty) {
      final bots = await db.getAllBots();
      final bot = bots.firstWhere(
        (item) => item['id']?.toString() == id,
        orElse: () => const {},
      );
      boundContextBotName = bot['name']?.toString() ?? id;
    }
    final audioCompression =
        await db.getKV('audio_compression_enabled') != 'false';
    final videoCompression =
        await db.getKV('video_compression_enabled') != 'false';
    final imageCompression =
        await db.getKV('image_compression_enabled') != 'false';
    if (mounted) {
      setState(() {
        _imageCompression = imageCompression;
        _audioCompression = audioCompression;
        _videoCompression = videoCompression;
        _haptics = prefs.getBool('tide_haptics_enabled') ?? true;
        _extraContext = prefs.getBool('extra_context_enabled') ?? false;
        _boundContextBotName = boundContextBotName;
      });
    }
  }

  Future<void> _setProtectedToggle({
    required String key,
    required String feature,
    required bool value,
    required String title,
    required String description,
    required Set<String> defaultWhitelist,
    required ValueChanged<bool> update,
  }) async {
    final capability = DeviceCapabilityService.instance;
    if (!value) {
      await (await SharedPreferences.getInstance()).setBool(key, false);
      if (mounted) setState(() => update(false));
      return;
    }
    if (!mounted) return;
    final approved =
        await TideDialogs.show<bool>(
          context: context,
          builder: (ctx) => TideDialogSurface(
            title: Text(title, style: const TextStyle(fontFamily: 'TideFont')),
            content: Text(
              description,
              style: const TextStyle(fontFamily: 'TideFont'),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('配置授权'),
              ),
            ],
          ),
        ) ??
        false;
    if (!approved || !mounted) return;
    final bots = await DBManager().getAllBots();
    if (!mounted || bots.isEmpty) return;
    final botId = await showTideSheet<String>(
      context: context,
      child: SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('选择可使用此能力的机器人')),
            for (final bot in bots)
              ListTile(
                title: Text(_botPickerLabel(bot, bots)),
                onTap: () => Navigator.pop(context, bot['id']?.toString()),
              ).withTidePress,
          ],
        ),
      ),
    );
    if (botId == null || botId.isEmpty) return;
    await capability.bindBot(feature, botId);
    final selected = await _chooseWhitelist(feature, defaultWhitelist);
    if (selected == null || selected.isEmpty) return;
    await capability.setWhitelist(feature, selected);
    await _requestMissingSystemPermissions(feature, selected);
    await (await SharedPreferences.getInstance()).setBool(key, true);
    if (mounted) setState(() => update(true));
  }

  Future<Set<String>?> _chooseWhitelist(
    String feature,
    Set<String> defaults,
  ) async {
    final existing = await DeviceCapabilityService.instance.whitelist(feature);
    final values = <String>{...defaults, ...existing};
    const labels = {
      'battery': '电量',
      'location': '位置（用于当地天气等按需信息）',
      'notifications': '最近通知内容',
      'app_usage': '应用使用时长',
    };
    values.removeWhere((value) => !labels.containsKey(value));
    values.addAll(defaults);
    if (!mounted) return null;
    return TideDialogs.show<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setLocal) => TideDialogSurface(
          title: const Text('选择允许项目', style: TextStyle(fontFamily: 'TideFont')),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.58,
            ),
            child: Scrollbar(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final entry in labels.entries)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: values.contains(entry.key),
                      title: Text(
                        entry.value,
                        style: const TextStyle(fontFamily: 'TideFont'),
                      ),
                      onChanged: (checked) => setLocal(() {
                        if (checked == true) {
                          values.add(entry.key);
                        } else {
                          values.remove(entry.key);
                        }
                      }),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, values),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _manageFeature(String feature, Set<String> defaults) async {
    final bots = await DBManager().getAllBots();
    if (!mounted || bots.isEmpty) {
      if (mounted) GlobalNotice.show('请先创建机器人');
      return;
    }
    final currentId = await DeviceCapabilityService.instance.boundBot(feature);
    final selectedId = await showTideSheet<String>(
      context: context,
      child: SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('选择授权机器人')),
            for (final bot in bots)
              ListTile(
                selected: bot['id']?.toString() == currentId,
                title: Text(_botPickerLabel(bot, bots)),
                onTap: () => Navigator.pop(context, bot['id']?.toString()),
              ).withTidePress,
          ],
        ),
      ),
    );
    if (selectedId == null || selectedId.isEmpty) return;
    await DeviceCapabilityService.instance.bindBot(feature, selectedId);
    final selected = await _chooseWhitelist(feature, defaults);
    if (selected == null) return;
    await DeviceCapabilityService.instance.setWhitelist(feature, selected);
    await _requestMissingSystemPermissions(feature, selected);
    await _load();
  }

  Future<void> _requestMissingSystemPermissions(
    String feature,
    Set<String> selected,
  ) async {
    final capability = DeviceCapabilityService.instance;
    final state = await capability.capabilityState();
    Future<void> explain(String message, Future<void> Function() open) async {
      if (!mounted) return;
      GlobalNotice.show(message, color: TideTheme.of(context).primary);
      await Future<void>.delayed(const Duration(milliseconds: 450));
      await open();
    }

    if (feature == DeviceCapabilityService.contextFeature) {
      if (selected.contains('location') &&
          state['locationPermission'] != true) {
        await Permission.location.request();
      }
      if (selected.contains('app_usage') && state['usageAccess'] != true) {
        await explain(
          '请在系统页面允许 SkyTide 查看使用情况访问权限',
          capability.openUsageAccessSettings,
        );
      }
      if (selected.contains('notifications') &&
          state['notificationAccess'] != true) {
        await explain(
          '请在系统页面开启 SkyTide 通知使用权',
          capability.openNotificationListenerSettings,
        );
      }
    }
  }

  Widget _featureFooter(String feature, Set<String> defaults) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        '启用的机器人：${_boundContextBotName ?? '未绑定'}',
        style: const TextStyle(fontFamily: 'TideFont', fontSize: 13),
      ),
      const SizedBox(height: 6),
      OutlinedButton.icon(
        onPressed: () => _manageFeature(feature, defaults),
        icon: const Icon(Icons.admin_panel_settings_outlined),
        label: const Text('管理权限'),
      ),
    ],
  );
  String _botPickerLabel(
    Map<String, dynamic> bot,
    List<Map<String, dynamic>> bots,
  ) {
    String nameOf(Map<String, dynamic> entry) =>
        entry['name']?.toString() ?? '未命名机器人';
    final name = nameOf(bot);
    final id = bot['id']?.toString() ?? '';
    final isDuplicate = bots.any(
      (entry) => entry['id']?.toString() != id && nameOf(entry) == name,
    );
    return isDuplicate && id.isNotEmpty ? '$name · $id' : name;
  }

  Widget _settingToggle({
    required String title,
    required String description,
    required bool value,
    required String setting,
    required void Function(bool) update,
  }) {
    final theme = TideTheme.of(context);
    return SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      title: Text(
        title,
        style: TextStyle(fontFamily: 'TideFont', color: theme.onGlassStrong),
      ),
      subtitle: TideSettingsDescription(description),
      value: value,
      onChanged: (enabled) async {
        await DBManager().setKV(setting, '$enabled');
        if (mounted) update(enabled);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return TideBackground(
      child: TideIslandScaffold(
        header: tidePageHeader(context, title: '高级设置'),
        body: (topInset) => ListView(
          padding: EdgeInsets.fromLTRB(16, topInset + 8, 16, 28),
          children: [
            const TideSettingsSectionHeader('媒体压缩'),
            TideSettingsGroup(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              dividerInset: 0,
              rows: [
                _settingToggle(
                  title: '自动压缩画质',
                  description: '图片压缩为最高 1080p 的 JPEG，动图保持原样。',
                  value: _imageCompression,
                  setting: 'image_compression_enabled',
                  update: (value) => setState(() => _imageCompression = value),
                ),
                _settingToggle(
                  title: '音频自动压缩',
                  description: '后台压缩为 M4A / AAC（64/96 kbps）。',
                  value: _audioCompression,
                  setting: 'audio_compression_enabled',
                  update: (value) => setState(() => _audioCompression = value),
                ),
                _settingToggle(
                  title: '视频自动压缩',
                  description: '发送后将视频压缩为最高 1080p、30 帧的 MP4。',
                  value: _videoCompression,
                  setting: 'video_compression_enabled',
                  update: (value) => setState(() => _videoCompression = value),
                ),
              ],
            ),
            const TideSettingsSectionHeader('交互反馈'),
            TideSettingsSurface(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('触感反馈'),
                subtitle: const TideSettingsDescription('点击按钮和卡片时轻微震动。'),
                value: _haptics,
                onChanged: (value) async {
                  await TideHaptics.setEnabled(value);
                  if (mounted) setState(() => _haptics = value);
                  if (value) TideHaptics.tap();
                },
              ),
            ),
            const TideSettingsSectionHeader('设备感知'),
            TideSettingsSurface(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      '额外信息感知',
                      style: TextStyle(fontFamily: 'TideFont'),
                    ),
                    subtitle: const TideSettingsDescription(
                      '向已绑定机器人提供授权的设备状态。',
                    ),
                    value: _extraContext,
                    onChanged: (value) => _setProtectedToggle(
                      key: 'extra_context_enabled',
                      feature: DeviceCapabilityService.contextFeature,
                      value: value,
                      title: '授权额外信息感知',
                      description: '启用后仍需逐项选择允许的信息；信息只在与当前问题有关时注入上下文。',
                      defaultWhitelist: const {'battery'},
                      update: (v) => _extraContext = v,
                    ),
                  ),
                  _featureFooter(DeviceCapabilityService.contextFeature, const {
                    'battery',
                  }),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class LogHistoryPage extends StatelessWidget {
  const LogHistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    return TideBackground(
      child: TideIslandScaffold(
        header: tidePageHeader(context, title: '历史日志'),
        body: (topInset) => FutureBuilder<List<AppLogSession>>(
          future: AppLogService.instance.history(),
          builder: (_, snapshot) {
            final logs = snapshot.data ?? const <AppLogSession>[];
            if (snapshot.connectionState != ConnectionState.done)
              return Center(
                child: CircularProgressIndicator(color: theme.primary),
              );
            if (logs.isEmpty)
              return Center(
                child: Text(
                  '暂无已保存日志',
                  style: TextStyle(
                    fontFamily: 'TideFont',
                    color: theme.onBackgroundWeak,
                  ),
                ),
              );
            return ListView.separated(
              padding: EdgeInsets.fromLTRB(16, topInset + 16, 16, 16),
              itemCount: logs.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final session = logs[i];
                return FrostCard(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Expanded(
                        child: TideInkButton(
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  LogSessionDetailPage(session: session),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${session.startedAt.toLocal()} · ${session.entries.length} 条${session.hasError ? ' · 含错误' : ''}',
                                style: TextStyle(
                                  fontFamily: 'TideFont',
                                  color: session.hasError
                                      ? Colors.redAccent
                                      : theme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                session.entries.isEmpty
                                    ? '空日志'
                                    : session.entries.first.message,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'TideFont',
                                  color: theme.onGlassStrong,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () async {
                          await AppLogService.instance.deleteSession(
                            session.id,
                          );
                          if (context.mounted)
                            Navigator.pushReplacement(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const LogHistoryPage(),
                              ),
                            );
                        },
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
