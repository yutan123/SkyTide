import 'dart:async';

import 'app_log_service.dart';
import 'db.dart';
import 'plugin_error.dart';

typedef PluginFailureSummary = ({int id, DateTime time});
typedef PluginFailure = ({DateTime time, String reason, String logs});

class PluginFailureStore {
  static final instance = PluginFailureStore();
  static const table = 'plugin_failures';
  static const schema = '''
    CREATE TABLE IF NOT EXISTS plugin_failures (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      plugin_id TEXT NOT NULL,
      happened_at INTEGER NOT NULL,
      reason TEXT NOT NULL,
      logs TEXT NOT NULL
    )
  ''';
  static const index = '''
    CREATE INDEX IF NOT EXISTS plugin_failures_by_plugin
    ON plugin_failures (plugin_id, happened_at DESC, id DESC)
  ''';
  static const _order = 'happened_at DESC, id DESC';
  static const maxRecords = 30;
  static const _maxLines = 40;
  final _recent = <String, List<String>>{};
  final _changes = StreamController<String>.broadcast();
  Stream<String> get changes => _changes.stream;

  void log(String pluginId, String message) {
    final lines = _recent.putIfAbsent(pluginId, () => []);
    final safe = _redact(message);
    final text = safe.length > 2000 ? '${safe.substring(0, 2000)}…' : safe;
    lines.add('[${DateTime.now().toIso8601String()}] $text');
    if (lines.length > _maxLines) lines.removeAt(0);
  }

  void clearRecent(String pluginId) => _recent.remove(pluginId);

  Future<void> record(
    String pluginId,
    String reason, {
    StackTrace? stackTrace,
    Object? cause,
  }) async {
    if (cause is PluginEnvironmentError) return;
    final time = DateTime.now();
    final safeReason = _redact(reason);
    final logs = [
      ...?_recent[pluginId],
      if (stackTrace != null) '\n宿主调用栈：\n${_redact(stackTrace.toString())}',
    ].join('\n');
    final db = await DBManager().database;
    await db.transaction((txn) async {
      await txn.insert(table, {
        'plugin_id': pluginId,
        'happened_at': time.millisecondsSinceEpoch,
        'reason': safeReason,
        'logs': logs,
      });
      await txn.rawDelete(
        'DELETE FROM $table WHERE plugin_id = ? AND id IN '
        '(SELECT id FROM $table WHERE plugin_id = ? '
        'ORDER BY $_order LIMIT -1 OFFSET ?)',
        [pluginId, pluginId, maxRecords],
      );
    });
    _changes.add(pluginId);
  }

  Future<Set<String>> pluginIds() async {
    final db = await DBManager().database;
    final rows = await db.query(table, distinct: true, columns: ['plugin_id']);
    return rows.map((row) => row['plugin_id'] as String).toSet();
  }

  static DateTime _time(Map<String, Object?> row) =>
      DateTime.fromMillisecondsSinceEpoch(row['happened_at'] as int);

  static final _credentials = RegExp(
    r'''((?:api[-_]?key|access[-_]?token|refresh[-_]?token|authorization|password|client[-_]?secret|cookie)\b["']?\s*[:=]\s*)(?:"[^"\r\n]*"|'[^'\r\n]*'|[^\s,;&}\]]+)''',
    caseSensitive: false,
  );
  static final _authHeader = RegExp(
    r'''(authorization\b["']?\s*[:=]\s*["']?)(?:basic|bearer)\s+[^\s"',;}&]+''',
    caseSensitive: false,
  );

  static String _redact(String text) => AppLogService.redact(
    text.replaceAllMapped(_authHeader, (match) => '${match[1]}[REDACTED]'),
  ).replaceAllMapped(_credentials, (match) => '${match[1]}[REDACTED]');

  Future<List<PluginFailureSummary>> list(String pluginId) async {
    final db = await DBManager().database;
    final rows = await db.query(
      table,
      columns: ['id', 'happened_at'],
      where: 'plugin_id = ?',
      whereArgs: [pluginId],
      orderBy: _order,
    );
    return [for (final row in rows) (id: row['id'] as int, time: _time(row))];
  }

  Future<PluginFailure?> detail(String pluginId, int recordId) async {
    final db = await DBManager().database;
    final rows = await db.query(
      table,
      where: 'plugin_id = ? AND id = ?',
      whereArgs: [pluginId, recordId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return (
      time: _time(row),
      reason: row['reason'] as String,
      logs: row['logs'] as String,
    );
  }

  Future<void> delete(String pluginId, {int? recordId}) async {
    final db = await DBManager().database;
    await db.delete(
      table,
      where: recordId == null ? 'plugin_id = ?' : 'plugin_id = ? AND id = ?',
      whereArgs: [pluginId, ?recordId],
    );
    _changes.add(pluginId);
  }
}
