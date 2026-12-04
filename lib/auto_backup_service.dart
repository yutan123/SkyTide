import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sqflite/sqflite.dart';
import 'db.dart';
import 'data_transfer.dart';
import 'full_backup_service.dart';

const backupChoices = <String, String>{
  'settings': '应用设置与接口配置',
  'chat': '聊天记录与通话记录',
  'memory': '记忆与世界书',
  'posts': '动态与评论',
  'diaries': '日记与生活日程',
  'stickers': '表情包',
  'plugins': '插件（含设置、凭据和私有文件）、Skill 与 MCP 配置',
  'media': '图片、视频、语音、头像与背景',
};

String _backupDay(DateTime time) => time.toIso8601String().substring(0, 10);

String automaticBackupFileName(DateTime time) {
  final local = time.toLocal();
  String digits(int value, int width) => value.toString().padLeft(width, '0');
  return 'SkyTide-backup-${_backupDay(local)}_'
      '${digits(local.hour, 2)}${digits(local.minute, 2)}'
      '${digits(local.second, 2)}${digits(local.millisecond, 3)}.zip';
}

bool automaticBackupIsDue({
  required DateTime now,
  required int days,
  required int last,
  int enabledSince = 0,
  Iterable<Map<String, dynamic>> published = const [],
}) {
  final local = now.toLocal();
  final epoch = local.millisecondsSinceEpoch;
  final interval = Duration(days: days).inMilliseconds;
  bool isRecent(int time) =>
      time > 0 && time <= epoch && epoch - time < interval;
  if ((enabledSince > 0 && epoch - enabledSince < interval) || isRecent(last)) {
    return false;
  }
  return !published.any(
    (file) =>
        file['date'] == _backupDay(local) ||
        isRecent((file['created'] as num?)?.toInt() ?? 0),
  );
}

Map<String, dynamic> autoBackupSettingsForSave(
  Map<String, dynamic> previous,
  Map<String, dynamic> next,
  DateTime now,
) {
  return {
    ...next,
    'enabledSince': switch ((previous['enabled'], next['enabled'])) {
      (_, false) => null,
      (true, true) => previous['enabledSince'],
      (_, true) => now.millisecondsSinceEpoch,
      _ => null,
    },
  };
}

class AutoBackupService {
  static const channel = MethodChannel('skytide.auto_backup');
  static const location = '下载/SkyTide/backup';
  static const configKey = 'auto_backup_config';
  static Map<String, dynamic> _decodeConfig(String? raw) => raw == null
      ? {
          'enabled': true,
          'days': 2,
          'keep': 3,
          'selected': backupChoices.keys.toList(),
        }
      : Map<String, dynamic>.from(jsonDecode(raw) as Map);

  static Future<Map<String, dynamic>> config() async =>
      _decodeConfig(await DBManager().getKV(configKey));

  static Future<Map<String, dynamic>> _updateConfig(
    Map<String, dynamic> Function(Map<String, dynamic>) update,
  ) async {
    // Both engines can see a new installation. Persist one activation time
    // without a stale write overwriting a concurrent settings change.
    final db = await DBManager().database;
    return db.transaction((tx) async {
      final rows = await tx.query(
        'kv_store',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: [configKey],
      );
      final previous = _decodeConfig(rows.firstOrNull?['value'] as String?);
      final next = update(previous);
      if (!identical(previous, next)) {
        await tx.insert('kv_store', {
          'key': configKey,
          'value': jsonEncode(next),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      return next;
    });
  }

  static Future<void> save(Map<String, dynamic> value) async {
    late final Map<String, dynamic> old;
    await _updateConfig((previous) {
      old = previous;
      return autoBackupSettingsForSave(previous, value, DateTime.now());
    });
    if (old['enabled'] != value['enabled']) {
      await syncSchedule(value['enabled'] == true);
    }
    if (old['keep'] != value['keep']) {
      // If another engine holds the lock, it will read the current setting
      // before its own rotation, or the next maintenance pass will apply it.
      await _withLock(() async {
        await _prune((await config())['keep'] as int);
        return true;
      });
    }
  }

  static Future<void> syncSchedule(bool enabled) =>
      channel.invokeMethod<void>('schedule', {'enabled': enabled});

  static Future<List<Map<String, dynamic>>> files() async {
    final rows = await channel.invokeListMethod<dynamic>('list') ?? [];
    return rows.map((r) => Map<String, dynamic>.from(r as Map)).toList();
  }

  static Future<void> delete(String uri) async {
    final deleted = await _withLock(() async {
      await channel.invokeMethod<void>('delete', {'uri': uri});
      return true;
    });
    if (!deleted) throw StateError('正在处理其他备份，请稍后重试');
  }

  static Future<void> open(String uri) =>
      channel.invokeMethod<void>('open', {'uri': uri});

  static Future<void> _prune(int keep) =>
      channel.invokeMethod<void>('prune', {'keep': keep});

  static Future<bool> _withLock(Future<bool> Function() action) async {
    // Shared by the foreground engine, WorkManager and settings maintenance.
    if (await channel.invokeMethod<bool>('lock') != true) return false;
    try {
      return await action();
    } finally {
      await channel.invokeMethod<void>('unlock');
    }
  }

  static Future<bool> run({bool force = false}) async {
    if (!force && DataTransfer.isBusy) return false;
    return _withLock(() async {
      var cfg = await config();
      // Apply retention to existing published backups even when no new
      // archive can be written or automatic creation is disabled.
      await _prune(cfg['keep'] as int);
      if (!force) {
        if (cfg['enabled'] != true) return false;
        final now = DateTime.now();
        final last =
            int.tryParse(await DBManager().getKV('auto_backup_last') ?? '') ??
            0;
        List<Map<String, dynamic>>? published;
        if (cfg['enabledSince'] == null) {
          // Older installs with a completed backup keep their existing cycle.
          // With no backup history, start the clock now without creating one.
          final epoch = now.millisecondsSinceEpoch;
          if (last <= 0 || last > epoch) published = await files();
          final existing = published == null ? last : _lastPublished(published);
          cfg = await _updateConfig((current) {
            if (current['enabled'] != true || current['enabledSince'] != null) {
              return current;
            }
            return {
              ...current,
              'enabledSince': existing > 0 && existing <= epoch
                  ? existing
                  : epoch,
            };
          });
        }
        if (cfg['enabled'] != true) return false;
        final enabledSince = cfg['enabledSince'] as int;
        final days = cfg['days'] as int;
        final recordedDue = automaticBackupIsDue(
          now: now,
          days: days,
          last: last,
          enabledSince: enabledSince,
        );
        if (!recordedDue ||
            !automaticBackupIsDue(
              now: now,
              days: days,
              last: last,
              enabledSince: enabledSince,
              published: published ?? await files(),
            )) {
          return false;
        }
      }
      return DataTransfer.exclusive(() async {
        final selected = (cfg['selected'] as List).cast<String>().toSet();
        if (selected.isEmpty) throw StateError('请至少选择一项备份内容');
        final backup = await FullBackupService.create(selection: selected);
        try {
          final now = DateTime.now();
          await channel.invokeMethod<void>('publish', {
            'path': backup.file.path,
            'name': automaticBackupFileName(now),
            'selected': selected.map((k) => backupChoices[k]).toList(),
          });
          await DBManager().setKV(
            'auto_backup_last',
            now.millisecondsSinceEpoch.toString(),
          );
          await _prune((await config())['keep'] as int);
          await DBManager().setKV('auto_backup_error', '');
          return true;
        } finally {
          await backup.file.parent.delete(recursive: true);
        }
      });
    });
  }

  static int _lastPublished(List<Map<String, dynamic>> files) {
    var latest = 0;
    for (final file in files) {
      final created = (file['created'] as num?)?.toInt() ?? 0;
      if (created > latest) latest = created;
    }
    return latest;
  }

  static Future<void> runDue() async {
    try {
      await run();
    } catch (e) {
      await DBManager().setKV('auto_backup_error', e.toString());
    }
  }
}

void startAutoBackupEngine() {
  WidgetsFlutterBinding.ensureInitialized();
  AutoBackupService.channel.setMethodCallHandler((call) async {
    if (call.method != 'run') throw MissingPluginException();
    try {
      await AutoBackupService.run();
      return true;
    } catch (e) {
      await DBManager().setKV('auto_backup_error', e.toString());
      rethrow;
    }
  });
  unawaited(AutoBackupService.channel.invokeMethod<void>('ready'));
}
