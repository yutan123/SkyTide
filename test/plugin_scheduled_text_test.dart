import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/plugin_task_store.dart';

import 'support/sqlite_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'scheduled texts are scoped, durable and editable only before claim',
    () async {
      final sqlite = SqliteBridge();
      await sqlite.open();
      addTearDown(sqlite.close);

      final due = DateTime.now().millisecondsSinceEpoch + 60000;
      const payload = {'text': '计划消息', 'nonce': 12345};
      await PluginTaskStore.schedule('plugin', 'bot', {
        'id': 'later',
        'at': due,
        'payload': payload,
      }, sendText: true);

      expect(await PluginTaskStore.claim(), isNull);
      expect(await PluginTaskStore.list('plugin', 'other-bot'), isEmpty);
      expect(
        await PluginTaskStore.cancel('other-plugin', 'bot', 'later'),
        isFalse,
      );
      expect(
        await PluginTaskStore.update('plugin', 'bot', {
          'id': 'later',
          'payload': {'text': '不应替换'},
        }),
        isFalse,
      );

      expect(
        await PluginTaskStore.update('plugin', 'bot', {
          'id': 'later',
          'at': due + 1000,
        }),
        isTrue,
      );
      final pending = (await PluginTaskStore.list('plugin', 'bot')).single;
      expect(pending['due_at'], due + 1000);
      expect(pending['kind'], 'sendText');
      expect(pending['interval_ms'], 0);

      await sqlite.execute('UPDATE plugin_tasks SET due_at = 0 WHERE id = ?', [
        'later',
      ]);
      final claim = (await PluginTaskStore.claim())!;
      expect(claim['kind'], 'sendText');
      expect(jsonDecode(claim['payload'] as String), payload);
      await PluginTaskStore.assertClaim(claim);
      expect(
        await PluginTaskStore.update('plugin', 'bot', {
          'id': 'later',
          'at': due,
        }),
        isFalse,
      );
      expect(await PluginTaskStore.cancel('plugin', 'bot', 'later'), isTrue);
      await expectLater(PluginTaskStore.assertClaim(claim), throwsStateError);
      expect(await PluginTaskStore.claim(), isNull);
    },
  );
}
