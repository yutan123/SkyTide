import 'tide_appearance_surface.dart';
import 'tide_glass_island.dart';
import 'tool_bot_scope_field.dart';
import 'android_selection_menu.dart';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'tide_button_feedback.dart';
import 'native_selectable_text.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'db.dart';
import 'skill_runtime.dart';
import 'skill_package.dart';
import 'theme.dart';
import 'wallpaper_readability.dart';
import 'ui_components.dart';

enum ToolManagerKind { skill, mcp }

class ToolManagerPage extends StatefulWidget {
  final ToolManagerKind kind;
  const ToolManagerPage({super.key, required this.kind});

  @override
  State<ToolManagerPage> createState() => _ToolManagerPageState();
}

class _ToolManagerPageState extends State<ToolManagerPage> {
  final _db = DBManager();
  List<Map<String, dynamic>> _items = const [];
  bool _loading = true;

  bool get _isSkill => widget.kind == ToolManagerKind.skill;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final rows = _isSkill
        ? await _db.querySkills()
        : await _db.queryMcpServers();
    if (mounted)
      setState(() {
        _items = rows;
        _loading = false;
      });
  }

  Future<void> _addSkill() async {
    Directory? packageDir;
    try {
      final result = await FilePicker.platform.pickFiles(
        withData: true,
        allowMultiple: true,
        type: FileType.any,
      );
      if (result == null) return;
      final file = result.files.first;
      final bytes =
          file.bytes ??
          (file.path == null ? null : await File(file.path!).readAsBytes());
      if (bytes == null) throw const FormatException('无法读取所选文件');
      SkillPackage package;
      try {
        package = SkillPackage.parse(file.name, bytes);
      } on SkillEntryChoice catch (choice) {
        if (!mounted) return;
        final entry = await TideDialogs.show<String>(
          context: context,
          builder: (dialogContext) => TideDialogSurface(
            child: TideDialogs.glassContent(
              context: dialogContext,
              children: [
                const Text(
                  '选择要导入的 Skill',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                for (final entry in choice.entries)
                  ListTile(
                    title: Text(entry),
                    onTap: () => Navigator.pop(dialogContext, entry),
                  ).withTidePress,
              ],
            ),
          ),
        );
        if (entry == null) return;
        package = SkillPackage.parse(file.name, bytes, entry: entry);
      }
      final validatedManifest = package.manifest;
      var title = validatedManifest['name'].toString();
      var description = validatedManifest['description']?.toString() ?? '';
      String? botScope =
          (await _db.querySkills())
                  .where((row) => row['id'] == validatedManifest['id'])
                  .firstOrNull?['bot_scope']
              as String?;
      if (!mounted) return;
      final accepted = await TideDialogs.show<bool>(
        context: context,
        builder: (dialogContext) {
          final theme = TideTheme.of(dialogContext);
          InputDecoration decoration(String label) => InputDecoration(
            labelText: label,
            labelStyle: TextStyle(color: theme.textWeak),
            filled: true,
            fillColor: theme.surfaceVariant,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: theme.primary),
            ),
          );
          return TideDialogSurface(
            child: TideDialogs.glassContent(
              context: dialogContext,
              children: [
                WallpaperText(
                  '导入 Skill',
                  style: TextStyle(
                    color: theme.textStrong,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 18),
                TextFormField(
                  contextMenuBuilder: androidTextContextMenu,
                  initialValue: title,
                  onChanged: (value) => title = value,
                  style: TextStyle(color: theme.textStrong),
                  cursorColor: theme.primary,
                  decoration: decoration('名称'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  contextMenuBuilder: androidTextContextMenu,
                  initialValue: description,
                  onChanged: (value) => description = value,
                  style: TextStyle(color: theme.textStrong),
                  cursorColor: theme.primary,
                  decoration: decoration('描述'),
                  minLines: 2,
                  maxLines: 4,
                ),
                const SizedBox(height: 12),
                WallpaperText(
                  '包含 ${package.files.length} 个文件、${(validatedManifest['tools'] as List).length} 个工具',
                  style: TextStyle(color: theme.textWeak, fontSize: 12),
                  secondary: true,
                ),
                if ((validatedManifest['script_files'] as List).isNotEmpty)
                  WallpaperText(
                    '附带脚本可读取；当前不支持运行脚本。',
                    style: TextStyle(color: theme.textWeak, fontSize: 12),
                    secondary: true,
                  ),
                ToolBotScopeField(
                  initialScope: botScope,
                  onChanged: (value) => botScope = value,
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: TideDialogs.glassButton(
                        '取消',
                        onTap: () => Navigator.pop(dialogContext, false),
                        color: theme.surfaceVariant,
                        textColor: theme.textStrong,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TideDialogs.glassButton(
                        '导入',
                        onTap: () {
                          if (title.trim().isNotEmpty)
                            Navigator.pop(dialogContext, true);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
      if (accepted == true) {
        validatedManifest['name'] = title.trim();
        validatedManifest['description'] = description.trim();
      }
      if (accepted != true) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      final id = validatedManifest['id'].toString();
      final dir = await getApplicationDocumentsDirectory();
      packageDir = Directory('${dir.path}/skills/$id/$now');
      await packageDir.create(recursive: true);
      for (final entry in package.files.entries) {
        final target = File('${packageDir.path}/${entry.key}');
        await target.parent.create(recursive: true);
        await target.writeAsBytes(entry.value, flush: true);
      }
      validatedManifest['storage_path'] = packageDir.path;
      final tools = (validatedManifest['tools'] as List)
          .map<Map<String, dynamic>>((raw) {
            final item = Map<String, dynamic>.from(raw as Map);
            return {
              'id': 'skill_tool_${id}_${item['name']}',
              'skill_id': id,
              'name': item['name'].toString(),
              'description': item['description']?.toString() ?? '',
              'executor': item['executor'].toString(),
              'schema_json': jsonEncode(
                item['input_schema'] ?? {'type': 'object'},
              ),
              'risk_level': item['risk_level']?.toString() ?? 'normal',
              'authorized': 0,
              'enabled': item['risk_level']?.toString() == 'sensitive' ? 0 : 1,
            };
          })
          .toList();
      await _db.saveSkill({
        'id': id,
        'name': validatedManifest['name'].toString(),
        'version': validatedManifest['version'].toString(),
        'description': validatedManifest['description']?.toString() ?? '',
        'manifest_json': jsonEncode(validatedManifest),
        'bot_scope': botScope,
        'enabled': 1,
        'status': 'ready',
        'updated_at': now,
      }, tools);
      packageDir = null;
      await _reload();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Skill 已导入并启用')));
      }
    } catch (error) {
      if (packageDir != null && await packageDir.exists())
        await packageDir.delete(recursive: true);
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('导入失败：$error')));
    }
  }

  Future<void> _discoverMcp(
    String id,
    String url, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 20),
  }) async {
    await _db.updateMcpStatus(id, 'connecting');
    final client = McpClient(url: url, headers: headers, timeout: timeout);
    try {
      final initialized = await client.initialize();
      final tools = await client.listTools();
      final resources = await client.listResourcesSafe();
      final prompts = await client.listPromptsSafe();
      await _db.saveMcpTools(id, tools);
      await _db.saveMcpMetadata(
        id,
        resources: resources,
        prompts: prompts,
        serviceDescription: initialized['instructions']?.toString() ?? '',
      );
      await _reload();
    } catch (error) {
      await _db.updateMcpStatus(id, 'error', McpClient.describeError(error));
      await _reload();
    } finally {
      try {
        await client.close();
      } catch (_) {
        // Session cleanup must not invalidate successful discovery.
      } finally {
        client.dispose();
      }
    }
  }

  Future<void> _addMcp() => _editMcp();

  Future<void> _editMcp([Map<String, dynamic>? item]) async {
    final editing = item != null;
    String? botScope = item?['bot_scope'] as String?;
    final id =
        item?['id']?.toString() ??
        'mcp_${DateTime.now().millisecondsSinceEpoch}';
    const storage = FlutterSecureStorage();
    try {
      final stored = editing
          ? await storage.read(key: 'mcp_headers_$id')
          : null;
      final headers = stored == null
          ? <String, String>{}
          : Map<String, String>.from(jsonDecode(stored) as Map);
      final authorization = headers.entries
          .where((entry) => entry.key.toLowerCase() == 'authorization')
          .map((entry) => entry.value)
          .firstOrNull;
      final originalToken =
          authorization != null &&
              authorization.toLowerCase().startsWith('bearer ')
          ? authorization.substring(7)
          : '';
      var name = item?['name']?.toString() ?? '';
      var packageDescription = item?['description']?.toString() ?? '';
      var url = item?['url']?.toString() ?? '';
      var token = originalToken;
      var showToken = false;
      var timeoutSeconds =
          (((item?['timeout_ms'] as num?)?.toInt() ?? 20000) ~/ 1000)
              .toString();
      var autoConnect = item?['auto_connect'] == 1;
      final formKey = GlobalKey<FormState>();
      if (!mounted) return;
      final accepted = await TideDialogs.show<bool>(
        context: context,
        builder: (dialogContext) {
          final theme = TideTheme.of(dialogContext);
          InputDecoration decoration(String label) => InputDecoration(
            labelText: label,
            labelStyle: TextStyle(color: theme.textWeak),
            filled: true,
            fillColor: theme.surfaceVariant,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(color: theme.primary),
            ),
          );
          return TideDialogSurface(
            child: Form(
              key: formKey,
              child: TideDialogs.glassContent(
                context: dialogContext,
                children: [
                  WallpaperText(
                    editing ? '编辑 MCP 服务' : '添加 MCP 服务',
                    style: TextStyle(
                      color: theme.textStrong,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    contextMenuBuilder: androidTextContextMenu,
                    initialValue: name,
                    onChanged: (value) => name = value,
                    style: TextStyle(color: theme.textStrong),
                    cursorColor: theme.primary,
                    decoration: decoration('名称'),
                    validator: (value) =>
                        value == null || value.trim().isEmpty ? '请输入名称' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    contextMenuBuilder: androidTextContextMenu,
                    initialValue: packageDescription,
                    onChanged: (value) => packageDescription = value,
                    minLines: 2,
                    maxLines: 4,
                    style: TextStyle(color: theme.textStrong),
                    cursorColor: theme.primary,
                    decoration: decoration('工具包描述（留空使用服务说明或工具摘要）'),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    contextMenuBuilder: androidTextContextMenu,
                    initialValue: url,
                    onChanged: (value) => url = value,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    style: TextStyle(color: theme.textStrong),
                    cursorColor: theme.primary,
                    decoration: decoration('Streamable HTTP URL'),
                    validator: (value) {
                      final uri = Uri.tryParse(value?.trim() ?? '');
                      return uri != null &&
                              (uri.scheme == 'https' || uri.scheme == 'http') &&
                              uri.host.isNotEmpty
                          ? null
                          : '请输入有效的 HTTP 或 HTTPS 地址';
                    },
                  ),
                  const SizedBox(height: 12),
                  StatefulBuilder(
                    builder: (context, setTokenState) => TextFormField(
                      contextMenuBuilder: androidTextContextMenu,
                      initialValue: token,
                      onChanged: (value) => token = value,
                      obscureText: !showToken,
                      autocorrect: false,
                      enableSuggestions: false,
                      style: TextStyle(color: theme.textStrong),
                      cursorColor: theme.primary,
                      decoration: decoration('Bearer Token（可选）').copyWith(
                        suffixIcon: IconButton(
                          tooltip: showToken ? '隐藏 Token' : '显示 Token',
                          color: theme.textWeak,
                          icon: Icon(
                            showToken
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                          ),
                          onPressed: () =>
                              setTokenState(() => showToken = !showToken),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    contextMenuBuilder: androidTextContextMenu,
                    initialValue: timeoutSeconds,
                    onChanged: (value) => timeoutSeconds = value,
                    keyboardType: TextInputType.number,
                    style: TextStyle(color: theme.textStrong),
                    cursorColor: theme.primary,
                    decoration: decoration('超时秒数（5–120）'),
                    validator: (value) {
                      final seconds = int.tryParse(value?.trim() ?? '');
                      return seconds != null && seconds >= 5 && seconds <= 120
                          ? null
                          : '请输入 5 到 120 之间的整数';
                    },
                  ),
                  const SizedBox(height: 12),
                  ToolBotScopeField(
                    initialScope: botScope,
                    onChanged: (value) => botScope = value,
                  ),
                  StatefulBuilder(
                    builder: (context, setDialogState) => Row(
                      children: [
                        Expanded(
                          child: WallpaperText(
                            '保存后自动连接',
                            style: TextStyle(color: theme.textStrong),
                          ),
                        ),
                        Switch.adaptive(
                          activeTrackColor: theme.primary,
                          activeThumbColor: Colors.white,
                          value: autoConnect,
                          onChanged: (value) =>
                              setDialogState(() => autoConnect = value),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: TideDialogs.glassButton(
                          '取消',
                          onTap: () => Navigator.pop(dialogContext, false),
                          color: theme.surfaceVariant,
                          textColor: theme.textStrong,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TideDialogs.glassButton(
                          '保存',
                          onTap: () {
                            if (formKey.currentState?.validate() == true) {
                              Navigator.pop(dialogContext, true);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
      if (accepted != true) return;
      final timeoutMs = int.parse(timeoutSeconds.trim()) * 1000;
      final connectionChanged =
          editing &&
          (url.trim() != item['url'] || token.trim() != originalToken);
      if (token.trim() != originalToken) {
        headers.removeWhere((key, _) => key.toLowerCase() == 'authorization');
      }
      if (token.trim().isNotEmpty) {
        headers.removeWhere((key, _) => key.toLowerCase() == 'authorization');
        headers['Authorization'] = 'Bearer ${token.trim()}';
      }
      final server = <String, dynamic>{
        if (item != null) ...item,
        'id': id,
        'name': name.trim(),
        'description': packageDescription.trim(),
        'service_description': connectionChanged
            ? ''
            : item?['service_description'] ?? '',
        'url': url.trim(),
        'headers_key': item?['headers_key'],
        'timeout_ms': timeoutMs,
        'auto_connect': autoConnect ? 1 : 0,
        'bot_scope': botScope,
        'resources_json': connectionChanged
            ? '[]'
            : item?['resources_json'] ?? '[]',
        'prompts_json': connectionChanged
            ? '[]'
            : item?['prompts_json'] ?? '[]',
        'enabled': item?['enabled'] ?? 1,
        'status': connectionChanged
            ? 'disconnected'
            : item?['status'] ?? 'disconnected',
        'error': connectionChanged ? null : item?['error'],
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      };
      if (headers.isEmpty) {
        await storage.delete(key: 'mcp_headers_$id');
      } else {
        await storage.write(key: 'mcp_headers_$id', value: jsonEncode(headers));
      }
      try {
        if (editing) {
          await _db.updateMcpServer(id, server, clearTools: connectionChanged);
        } else {
          await _db.saveMcpServer(server);
        }
      } catch (_) {
        // Keep credentials aligned with the previous configuration on failure.
        if (stored == null) {
          await storage.delete(key: 'mcp_headers_$id');
        } else {
          await storage.write(key: 'mcp_headers_$id', value: stored);
        }
        rethrow;
      }
      await _reload();
      if (autoConnect && server['enabled'] == 1) {
        await _discoverMcp(
          id,
          url.trim(),
          headers: headers,
          timeout: Duration(milliseconds: timeoutMs),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('保存 MCP 服务失败，请稍后重试')));
      }
    }
  }

  Future<void> _showToolDescription(
    BuildContext sheetContext,
    Map<String, dynamic> tool,
  ) async {
    await TideDialogs.show<void>(
      context: sheetContext,
      builder: (dialogContext) {
        final theme = TideTheme.of(dialogContext);
        final description = tool['description']?.toString().trim() ?? '';
        return TideDialogSurface(
          // Keep selectable text in the same Flutter layer as the animated
          // dialog. Android TextViews use a separate composition/measurement
          // path and can shift or clip while this surface scales.
          child: SelectionArea(
            child: TideDialogs.glassContent(
              context: dialogContext,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.extension_rounded,
                      color: theme.primary,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: WallpaperText(
                        '工具详情',
                        style: TextStyle(
                          color: theme.textStrong,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(dialogContext),
                      icon: Icon(Icons.close_rounded, color: theme.textWeak),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                WallpaperText(
                  tool['name']?.toString() ?? '',
                  style: TextStyle(
                    color: theme.textStrong,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  '完整说明',
                  style: TextStyle(
                    color: theme.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                WallpaperText(
                  description.isEmpty ? '此工具暂未提供描述。' : description,
                  style: TextStyle(
                    color: theme.textStrong,
                    fontSize: 14,
                    height: 1.7,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _editBotScope(Map<String, dynamic> item) async {
    final skill = _isSkill;
    final rows = skill ? await _db.querySkills() : await _db.queryMcpServers();
    final current = rows.where((row) => row['id'] == item['id']).firstOrNull;
    if (!mounted || current == null) return;
    final result = await showToolBotScopePicker(
      context,
      initialScope: current['bot_scope'] as String?,
    );
    if (result == null) return;
    try {
      await _db.setToolBotScope(
        item['id'].toString(),
        skill: skill,
        scope: result.scope,
      );
      await _reload();
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('机器人设置保存失败，请重试')));
    }
  }

  Future<void> _showDetails(Map<String, dynamic> item) async {
    final id = item['id'].toString();
    final tools =
        (_isSkill ? await _db.querySkillTools(id) : await _db.queryMcpTools(id))
            .map((tool) => Map<String, dynamic>.from(tool))
            .toList();
    if (!mounted) return;
    final updatingTools = <String>{};
    await showTideSheet<void>(
      context: context,
      height: MediaQuery.sizeOf(context).height * .72,
      child: Builder(
        builder: (sheetContext) => StatefulBuilder(
          builder: (sheetContext, setSheetState) => SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              children: [
                Text(
                  item['name']?.toString() ?? '',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  _isSkill
                      ? (item['description']?.toString() ?? '')
                      : '${item['url']}\n状态：${item['status']}',
                ),
                const SizedBox(height: 8),
                Text(
                  '工具包 · ${tools.where((t) => t['enabled'] == 1 && (!_isSkill || t['risk_level'] != 'sensitive' || t['authorized'] == 1)).length} 个可用工具',
                ),
                if (!_isSkill)
                  for (final description in [
                    item['description']?.toString().trim() ?? '',
                    item['service_description']?.toString().trim() ?? '',
                  ].where((value) => value.isNotEmpty).take(1))
                    Text(description),
                const SizedBox(height: 16),
                if (_isSkill) ...[
                  const Text('指引与附带文件'),
                  NativeSelectableText(
                    (jsonDecode(item['manifest_json'].toString())
                                as Map)['instructions']
                            ?.toString() ??
                        '此技能通过工具提供能力',
                    nativeInteraction: true,
                  ),
                  Text(
                    '文件：${(jsonDecode(item['manifest_json'].toString()) as Map)['files'] ?? []}',
                  ),
                  if (((jsonDecode(item['manifest_json'].toString())
                                  as Map)['script_files']
                              as List? ??
                          [])
                      .isNotEmpty)
                    const Text('附带脚本可读取，当前没有脚本运行环境；HTTP、MCP 工具可执行。'),
                  const SizedBox(height: 16),
                ],
                Text(
                  _isSkill ? '可执行工具' : '已发现工具',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                for (final tool in tools)
                  _ToolToggleRow(
                    title: tool['name']?.toString() ?? '',
                    subtitle: [
                      tool['description']?.toString() ?? '',
                      if (_isSkill && tool['risk_level'] == 'sensitive') '需要授权',
                    ].where((value) => value.isNotEmpty).join(' · '),
                    onTap: () => _showToolDescription(sheetContext, tool),
                    value: tool['enabled'] == 1,
                    onChanged: (enabled) async {
                      final toolId = tool['id'].toString();
                      if (!updatingTools.add(toolId)) return;
                      try {
                        if (_isSkill &&
                            enabled &&
                            tool['risk_level'] == 'sensitive' &&
                            tool['authorized'] != 1) {
                          final approved = await TideDialogs.show<bool>(
                            context: sheetContext,
                            builder: (dialogContext) => TideDialogSurface(
                              child: TideDialogs.glassContent(
                                context: dialogContext,
                                children: [
                                  const Text(
                                    '授权敏感工具',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    '允许 ${tool['name']} 访问其声明的外部能力。可随时在此处撤销授权。',
                                  ),
                                  const SizedBox(height: 16),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TideDialogs.glassButton(
                                          '取消',
                                          onTap: () => Navigator.pop(
                                            dialogContext,
                                            false,
                                          ),
                                          color: TideTheme.of(
                                            dialogContext,
                                          ).surface,
                                          textColor: TideTheme.of(
                                            dialogContext,
                                          ).textStrong,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: TideDialogs.glassButton(
                                          '授权',
                                          onTap: () => Navigator.pop(
                                            dialogContext,
                                            true,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                          if (approved != true) return;
                          await _db.setSkillToolAuthorized(
                            tool['id'].toString(),
                            true,
                          );
                          tool['authorized'] = 1;
                        }
                        if (_isSkill) {
                          await _db.setSkillToolEnabled(
                            tool['id'].toString(),
                            enabled,
                          );
                        } else {
                          await _db.setMcpToolEnabled(
                            tool['id'].toString(),
                            enabled,
                          );
                        }
                        if (sheetContext.mounted) {
                          setSheetState(
                            () => tool['enabled'] = enabled ? 1 : 0,
                          );
                        }
                        await _reload();
                      } catch (_) {
                        if (sheetContext.mounted) {
                          ScaffoldMessenger.of(sheetContext).showSnackBar(
                            const SnackBar(content: Text('更新工具状态失败，请重试')),
                          );
                        }
                      } finally {
                        updatingTools.remove(toolId);
                      }
                    },
                  ),
                if (!_isSkill) ...[
                  const SizedBox(height: 12),
                  _McpCachedMetadata(
                    label: '资源',
                    rawJson: item['resources_json']?.toString() ?? '[]',
                    nameKey: 'name',
                  ),
                  const SizedBox(height: 12),
                  _McpCachedMetadata(
                    label: '提示词',
                    rawJson: item['prompts_json']?.toString() ?? '[]',
                    nameKey: 'name',
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    return TideBackground(
      child: TideIslandScaffold(
        header: tidePageHeader(
          context,
          title: _isSkill ? 'Skill 管理' : 'MCP 管理',
          actions: [
            IconButton(
              tooltip: '添加',
              icon: const Icon(Icons.add_rounded),
              onPressed: _isSkill ? _addSkill : _addMcp,
            ),
          ],
        ),
        body: (topInset) => _loading
            ? const Center(child: CircularProgressIndicator())
            : _items.isEmpty
            ? Center(child: Text(_isSkill ? '暂无 Skill' : '暂无 MCP 服务'))
            : ListView.separated(
                padding: EdgeInsets.fromLTRB(16, topInset + 12, 16, 24),
                itemCount: _items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final item = _items[index];
                  return TideDecoratedCard(
                    decoration: BoxDecoration(
                      color: theme.surface.withValues(alpha: .62),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: .04),
                          blurRadius: 16,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: TideInkButton(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => _showDetails(item),
                      onLongPress: _isSkill ? null : () => _editMcp(item),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          item['name']?.toString() ?? '',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      if (_isSkill &&
                                          item['recommended'] == 1) ...[
                                        const SizedBox(width: 4),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: theme.primary.withValues(
                                              alpha: .2,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                          child: Text(
                                            '推荐',
                                            style: TextStyle(
                                              color: theme.primary,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  WallpaperText(
                                    _isSkill
                                        ? 'v${item['version']} · ${item['status']}'
                                        : '${item['url']} · ${item['status']}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: theme.onGlassWeak,
                                      fontSize: 12,
                                    ),
                                    secondary: true,
                                  ),
                                ],
                              ),
                            ),
                            if (_isSkill)
                              IconButton(
                                tooltip: '修改启用机器人',
                                icon: const Icon(Icons.group_outlined),
                                onPressed: () => _editBotScope(item),
                              ),
                            if (!_isSkill)
                              IconButton(
                                tooltip: '刷新连接',
                                icon: const Icon(Icons.refresh_rounded),
                                onPressed: item['enabled'] != 1
                                    ? null
                                    : () => _connectMcpItem(item),
                              ),
                            if (!(_isSkill && item['built_in'] == 1))
                              IconButton(
                                tooltip: '删除',
                                icon: const Icon(Icons.delete_outline_rounded),
                                onPressed: () => _deleteItem(item),
                              ),
                            Switch.adaptive(
                              activeTrackColor: theme.primary,
                              activeThumbColor: Colors.white,
                              value: item['enabled'] == 1,
                              onChanged: (enabled) async {
                                if (_isSkill) {
                                  await _db.setSkillEnabled(
                                    item['id'].toString(),
                                    enabled,
                                  );
                                } else {
                                  await _db.setMcpServerEnabled(
                                    item['id'].toString(),
                                    enabled,
                                  );
                                  if (enabled) await _connectMcpItem(item);
                                }
                                await _reload();
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Future<void> _connectMcpItem(Map<String, dynamic> item) async {
    final stored = await const FlutterSecureStorage().read(
      key: 'mcp_headers_${item['id']}',
    );
    final headers = stored == null
        ? const <String, String>{}
        : Map<String, String>.from(jsonDecode(stored) as Map);
    await _discoverMcp(
      item['id'].toString(),
      item['url'].toString(),
      headers: headers,
      timeout: Duration(
        milliseconds: (item['timeout_ms'] as num?)?.toInt() ?? 20000,
      ),
    );
  }

  Future<void> _deleteItem(Map<String, dynamic> item) async {
    if (_isSkill && item['built_in'] == 1) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('内置Skill无法删除')));
      return;
    }
    final confirmed = await TideDialogs.show<bool>(
      context: context,
      builder: (dialogContext) => TideDialogSurface(
        child: TideDialogs.glassContent(
          context: dialogContext,
          children: [
            const Text(
              '确认删除',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text('删除“${item['name']}”后，其配置和工具状态将被移除。'),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TideDialogs.glassButton(
                    '取消',
                    onTap: () => Navigator.pop(dialogContext, false),
                    color: TideTheme.of(dialogContext).surface,
                    textColor: TideTheme.of(dialogContext).textStrong,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TideDialogs.glassButton(
                    '删除',
                    onTap: () => Navigator.pop(dialogContext, true),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    final id = item['id'].toString();
    if (_isSkill) {
      await _db.deleteSkill(id);
    } else {
      await _db.deleteMcpServer(id);
      await const FlutterSecureStorage().delete(key: 'mcp_headers_$id');
    }
    await _reload();
  }
}

class _ToolToggleRow extends StatelessWidget {
  const _ToolToggleRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    return TideDecoratedCard(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: theme.surfaceVariant,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .035),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: TideInkButton(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 12, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: theme.primary.withValues(alpha: .10),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.extension_rounded,
                        size: 19,
                        color: theme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: WallpaperText(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: theme.onGlassStrong,
                          fontSize: 14,
                          height: 1.4,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Switch.adaptive(
                      activeTrackColor: theme.primary,
                      activeThumbColor: Colors.white,
                      value: value,
                      onChanged: onChanged,
                    ),
                  ],
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  WallpaperText(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.onGlassWeak,
                      fontSize: 13,
                      height: 1.55,
                    ),
                    secondary: true,
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      '查看完整说明',
                      style: TextStyle(
                        color: theme.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: theme.primary,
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
}

class _McpCachedMetadata extends StatelessWidget {
  const _McpCachedMetadata({
    required this.label,
    required this.rawJson,
    required this.nameKey,
  });

  final String label;
  final String rawJson;
  final String nameKey;

  @override
  Widget build(BuildContext context) {
    List<dynamic> entries;
    try {
      final decoded = jsonDecode(rawJson);
      entries = decoded is List ? decoded : const [];
    } catch (_) {
      entries = const [];
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.titleMedium),
        if (entries.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('暂无缓存内容', style: TextStyle(color: Colors.grey)),
          ),
        for (final entry in entries)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: TideTheme.of(context).surface.withValues(alpha: .45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry is Map
                        ? entry[nameKey]?.toString() ?? '未命名'
                        : entry.toString(),
                  ),
                  if (entry is Map && entry['description'] != null) ...[
                    const SizedBox(height: 3),
                    WallpaperText(
                      entry['description'].toString(),
                      style: TextStyle(
                        color: TideTheme.of(context).textWeak,
                        fontSize: 12,
                      ),
                      secondary: true,
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}
