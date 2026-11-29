import 'dart:convert';

import 'db.dart';
import 'plugin_contract.dart';

/// This plugin is supplied by the host, not loaded from an installed ZIP.
abstract final class BuiltinPlatformEditor {
  static const id = PluginContract.builtinPlatformEditorId;
  static const _key = 'builtin_platform_editor_state';
  static const manifest = <String, dynamic>{
    'id': id,
    'name': 'SkyTide 平台编辑器',
    'author': 'SkyTide 内置',
    'version': '1.0.0',
    'description':
        '开启后，机器人可直接编辑 SkyTide 设置，无需逐次确认。'
        '需要你输入或选择文件时仍会打开对应界面。关闭后，机器人和第三方插件都无法调用编辑器。'
        '此插件随 App 提供，不能卸载或单独更新。',
  };

  /// Each switch change invalidates requests that were waiting for user input.
  static Future<String?> enabledRevision() async {
    final state = await DBManager().getKV(_key);
    if (state == null) return 'on';
    return state.startsWith('on:') ? state : null;
  }

  static Future<bool> enabled() async => await enabledRevision() != null;

  static Future<void> setEnabled(bool enabled) => DBManager().setKV(
    _key,
    '${enabled ? 'on' : 'off'}:${DateTime.now().microsecondsSinceEpoch}',
  );

  static Future<Map<String, dynamic>> listRow() async => {
    ...manifest,
    'enabled': await enabled() ? 1 : 0,
    'manifest_json': jsonEncode(manifest),
  };
}
