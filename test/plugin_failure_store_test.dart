import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/db.dart';
import 'package:skytide/plugin_error.dart';
import 'package:skytide/plugin_failure_store.dart';
import 'package:skytide/plugin_service.dart';
import 'package:skytide/plugin_system.dart';

import 'support/sqlite_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('environment interruptions do not create history or badges', () async {
    final sqlite = SqliteBridge();
    await sqlite.open();
    addTearDown(sqlite.close);
    final store = PluginFailureStore.instance;
    const id = 'test.disconnect';
    final changes = <String>[];
    final subscription = store.changes.listen(changes.add);
    addTearDown(subscription.cancel);
    final disconnect = PluginEnvironmentError('插件执行进程服务已断开');

    await store.record(id, '运行环境中断：$disconnect', cause: disconnect);
    await store.record(id, '自动恢复失败：$disconnect', cause: disconnect);
    expect(await store.pluginIds(), isEmpty);
    expect(await store.list(id), isEmpty);
    expect(changes, isEmpty);

    // Match the source, not the text: plugin code can throw the same words.
    final pluginError = StateError(disconnect.message);
    await store.record(id, '插件脚本异常：$pluginError', cause: pluginError);
    expect(await store.pluginIds(), {id});
    expect(await store.list(id), hasLength(1));
    expect(changes, [id]);
  });

  test('a real startup failure is recorded by the plugin service', () async {
    final sqlite = SqliteBridge();
    await sqlite.open();
    addTearDown(sqlite.close);
    const id = 'test.missingentry';
    final manifest = {
      'id': id,
      'name': 'Missing entry',
      'author': 'Fixture',
      'version': '1.0.0',
      'entry': 'missing.js',
    };
    final row = {
      'id': id,
      'name': manifest['name'],
      'author': manifest['author'],
      'version': manifest['version'],
      'enabled': 1,
      'updated_at': 0,
      'manifest_json': jsonEncode(manifest),
    };
    await (await PluginSystem.instance.packageFor(row)).directory.create();
    await DBManager().savePlugin(row);
    final store = PluginFailureStore.instance;
    final saved = store.changes.firstWhere((changed) => changed == id);
    await PluginService.instance.initialize();
    await saved.timeout(const Duration(seconds: 3));
    final record = (await store.list(id)).single;
    final detail = (await store.detail(id, record.id))!;
    expect(detail.reason, contains('启动或配置同步失败'));
    expect(detail.reason, contains('missing.js'));
    expect(detail.logs, contains('宿主调用栈'));
  });

  test(
    'stores full errors, redacts credentials, and isolates record deletion',
    () async {
      final sqlite = SqliteBridge();
      await sqlite.open();
      addTearDown(sqlite.close);
      final store = PluginFailureStore.instance;
      const id = 'test.history';
      const other = 'test.other';
      final reason = '${'x' * 1200}\nfailed: api_key=secret-value';
      await store.record(other, 'not this plugin');
      store.log(id, 'Bearer private-token');
      store.log(id, 'Authorization: Basic private-basic');
      store.log(id, 'request failed after waiting');
      await store.record(
        id,
        reason,
        stackTrace: StackTrace.fromString('fake frame'),
      );
      store.clearRecent(id);
      await DBManager().close();

      final record = (await store.list(id)).single;
      final detail = (await store.detail(id, record.id))!;
      expect(detail.time, record.time);
      expect(detail.reason, '${'x' * 1200}\nfailed: api_key=[REDACTED]');
      expect(detail.logs, contains('request failed after waiting'));
      expect(detail.logs, contains('fake frame'));
      expect(detail.logs, isNot(contains('private-token')));
      expect(detail.logs, isNot(contains('private-basic')));
      expect(await store.detail(other, record.id), isNull);
      await store.delete(other, recordId: record.id);
      expect(await store.list(id), hasLength(1));

      for (var i = 0; i < PluginFailureStore.maxRecords; i++) {
        await store.record(id, 'error $i');
      }
      final history = await store.list(id);
      expect(history, hasLength(PluginFailureStore.maxRecords));
      expect(await store.detail(id, record.id), isNull);
      expect((await store.detail(id, history.first.id))!.reason, 'error 29');
      await store.delete(id, recordId: history.first.id);
      expect(await store.list(id), hasLength(29));
      await store.delete(id);
      expect(await store.list(id), isEmpty);
      expect(await store.pluginIds(), {other});
    },
  );
}
