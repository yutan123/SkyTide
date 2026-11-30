import 'dart:convert';

import 'plugin_contract.dart';
import 'plugin_event_policy.dart';

/// Manifest-only preflight. Permissions and event hooks are intentionally shareable.
class PluginConflicts {
  static final _id = RegExp(
    r'^skytide[a-z0-9_.-]{0,57}$',
    caseSensitive: false,
  );

  static Set<String> declared(Object? value, String ownId) {
    if (value == null) return {};
    if (value is! List || value.length > 64) {
      throw const FormatException('conflicts 最多声明 64 个插件 ID');
    }
    final ids = <String>{};
    for (final id in value) {
      if (id is! String ||
          !_id.hasMatch(id) ||
          PluginContract.isBuiltIn(id) ||
          id.toLowerCase() == ownId.toLowerCase() ||
          !ids.add(id.toLowerCase())) {
        throw const FormatException('conflicts 包含无效、重复或自身的插件 ID');
      }
    }
    return ids;
  }

  static void check(
    Map<String, dynamic> candidate,
    Iterable<Map<String, dynamic>> installed,
  ) {
    final candidateId = candidate['id'] as String;
    final declaredIds = declared(candidate['conflicts'], candidateId);
    final commands = PluginEventPolicy.commands(candidate['commands']).toSet();
    final messages = <String>[];
    for (final row in installed) {
      if (row['enabled'] != 1 || row['id'] == candidateId) continue;
      final otherId = row['id'] as String;
      final other = jsonDecode(row['manifest_json'] as String) as Map;
      final reasons = <String>[
        if (declaredIds.contains(otherId.toLowerCase()) ||
            declared(
              other['conflicts'],
              otherId,
            ).contains(candidateId.toLowerCase()))
          '清单声明不兼容',
      ];
      final shared =
          commands
              .intersection(
                PluginEventPolicy.commands(other['commands']).toSet(),
              )
              .toList()
            ..sort();
      if (shared.isNotEmpty) {
        reasons.add('聊天命令重复：${shared.map((name) => '/$name').join('、')}');
      }
      if (reasons.isNotEmpty) {
        messages.add(
          '${other['name'] ?? otherId}（$otherId）：${reasons.join('；')}',
        );
      }
    }
    if (messages.isNotEmpty) {
      throw PluginConflictException(messages..sort());
    }
  }
}

class PluginConflictException implements Exception {
  final List<String> conflicts;

  PluginConflictException(Iterable<String> conflicts)
    : conflicts = List.unmodifiable(conflicts);

  @override
  String toString() => '与已启用插件冲突，请先停用对应插件：\n${conflicts.join('\n')}';
}
