import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:skytide/builtin_platform_editor.dart';
import 'package:skytide/db.dart';
import 'package:skytide/platform_editor.dart';
import 'package:skytide/plugin_service.dart';
import 'package:skytide/plugin_system.dart';

import 'support/sqlite_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final db = DBManager();
  late SqliteBridge sqlite;
  late PlatformEditor editor;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sqlite = SqliteBridge();
    await sqlite.open();
    await (await db.database).insert('bots', {'id': 'me', 'name': 'Me'});
    await (await db.database).insert('bots', {'id': 'other', 'name': 'Other'});
    editor = PlatformEditor(
      available: () => true,
      form: (_, _, _, _) async => {},
    );
  });
  tearDown(() async => sqlite.close());

  test(
    'cancellation, another in-flight request, lost foreground and revoked caller do not write',
    () async {
      final started = Completer<void>();
      final selection = Completer<Map<String, Object?>?>();
      var foreground = true;
      editor = PlatformEditor(
        available: () => foreground,
        form: (_, _, _, _) {
          started.complete();
          return selection.future;
        },
      );
      final first = editor.call('robot.update', {
        'robotId': 'me',
        'name': 'Changed',
      }, source: 'plugin');
      await started.future;
      expect(
        (await editor.call('providers.list', {}, source: 'plugin'))['ok'],
        false,
      );
      foreground = false;
      selection.complete({});
      expect((await first)['ok'], false);
      expect(
        (await editor.call('robot.update', {
          'robotId': 'me',
          'name': 'Changed',
        }, source: 'plugin'))['ok'],
        false,
      );
      editor = PlatformEditor(
        available: () => true,
        form: (_, _, _, _) async => null,
      );
      expect(
        (await editor.call('robot.update', {
          'robotId': 'me',
          'name': 'Changed',
        }, source: 'plugin'))['ok'],
        false,
      );
      var checks = 0;
      editor = PlatformEditor(
        available: () => true,
        form: (_, _, _, _) async => {},
      );
      expect(
        (await editor.call(
          'robot.update',
          {'robotId': 'me', 'name': 'Changed'},
          source: 'plugin',
          check: () async {
            if (++checks > 1) throw StateError('revoked');
          },
        ))['ok'],
        false,
      );
      expect((await db.getBotById('me'))?['name'], 'Me');
    },
  );

  test(
    'built-in switch controls robot writes without changing plugin approval',
    () async {
      var formCalls = 0;
      editor = PlatformEditor(
        available: () => true,
        form: (_, _, _, _) async {
          formCalls++;
          return null;
        },
      );
      final plugins = PluginService.instance;
      final system = PluginSystem.instance;
      const id = BuiltinPlatformEditor.id;
      expect(await system.list(), isEmpty);
      final builtIn = (await system.list(includeBuiltIn: true)).single;
      expect(builtIn['id'], id);
      expect(builtIn['name'], 'SkyTide 平台编辑器');
      expect(builtIn['author'], 'SkyTide');
      expect(builtIn['version'], '1.0.0');
      expect(builtIn['enabled'], 1);
      expect((await system.packageFor(builtIn)).hasProgram, false);
      expect(
        (await editor.call(
          'robot.update',
          {'name': 'Direct'},
          source: 'bot',
          robotId: 'me',
        ))['ok'],
        true,
      );
      expect(formCalls, 0);

      await plugins.setEnabled(id, false);
      expect((await system.list(includeBuiltIn: true)).single['enabled'], 0);
      expect(
        (await editor.call(
          'robot.update',
          {'name': 'Blocked'},
          source: 'bot',
          robotId: 'me',
        ))['ok'],
        false,
      );
      expect(formCalls, 0);

      expect(
        (await editor.call('robot.update', {
          'robotId': 'me',
          'name': 'Rejected',
        }, source: 'plugin'))['ok'],
        false,
      );
      expect(formCalls, 1);
      expect((await db.getBotById('me'))?['name'], 'Direct');
      await plugins.setEnabled(id, true);
      expect(await BuiltinPlatformEditor.enabled(), true);
      await expectLater(plugins.delete(id), throwsFormatException);
      await expectLater(system.delete(id), throwsFormatException);
      await expectLater(
        plugins.updateZip(id.toUpperCase(), 'never-opened.zip'),
        throwsFormatException,
      );
      expect(await BuiltinPlatformEditor.enabled(), true);
    },
  );

  test(
    'switching robot tools does not invalidate plugin approval in progress',
    () async {
      final started = Completer<void>();
      final approval = Completer<Map<String, Object?>>();
      editor = PlatformEditor(
        available: () => true,
        form: (_, _, _, _) {
          started.complete();
          return approval.future;
        },
      );
      final pending = editor.call('robot.update', {
        'robotId': 'me',
        'name': 'Approved',
      }, source: 'plugin');
      await started.future;
      await BuiltinPlatformEditor.setEnabled(false);
      approval.complete({});
      expect((await pending)['ok'], true);
      expect((await db.getBotById('me'))?['name'], 'Approved');
    },
  );

  test(
    'switching off and back on invalidates an open robot input form',
    () async {
      final started = Completer<void>();
      final input = Completer<Map<String, Object?>>();
      editor = PlatformEditor(
        available: () => true,
        form: (_, _, _, _) {
          started.complete();
          return input.future;
        },
      );
      final pending = editor.call(
        'user.request',
        {'title': 'Question', 'message': 'Provide a name'},
        source: 'bot',
        robotId: 'me',
      );
      await started.future;
      await BuiltinPlatformEditor.setEnabled(false);
      await BuiltinPlatformEditor.setEnabled(true);
      input.complete({'name': 'Do not return'});
      final result = await pending;
      expect(result['ok'], false);
      expect(result.containsKey('values'), false);
    },
  );

  test(
    'world-book edits honor ownership without a per-entry injection switch',
    () async {
      final changed = await editor.call(
        'robot.update',
        {
          'robotId': 'other',
          'name': 'Changed',
          'personality': 'Curious',
          'speakingStyle': 'Brief',
        },
        robotId: 'me',
        source: 'bot',
      );
      expect(changed['ok'], true);
      expect((await db.getBotById('me'))?['desc'], 'Curious');
      expect((await db.getBotById('me'))?['prompt'], 'Brief');
      expect((await db.getBotById('other'))?['name'], 'Other');
      final add = await editor.call(
        'worldBook.add',
        {
          'content': 'Do not share',
          'category': '规则',
          'enabled': false,
          'keywords': ['privacy'],
        },
        robotId: 'other',
        source: 'bot',
      );
      expect(add['ok'], true);
      final id = add['id'];
      final database = await db.database;
      expect((await db.queryMemories('other')).single['id'], id);
      expect((await db.queryMemories('other')).single['enabled'], 1);
      // A backup from an older version may still mark an entry as disabled.
      await database.update(
        'memories',
        {'enabled': 0},
        where: 'id = ?',
        whereArgs: [id],
      );
      expect((await db.queryMemories('other')).single['id'], id);
      expect(
        (await db.queryMemoriesRelevant('other', 'share')).single['id'],
        id,
      );
      final listed = await editor.call(
        'worldBook.list',
        {},
        source: 'bot',
        robotId: 'other',
      );
      expect((listed['entries'] as List).single.containsKey('enabled'), false);
      expect(
        (await editor.call(
          'worldBook.update',
          {'id': id, 'content': 'Wrong robot'},
          robotId: 'me',
          source: 'bot',
        ))['ok'],
        false,
      );
      expect(
        (await editor.call(
          'worldBook.update',
          {'id': id, 'content': 'Updated', 'enabled': true},
          robotId: 'other',
          source: 'bot',
        ))['ok'],
        true,
      );
      final updated = (await db.queryMemories('other')).single;
      expect(updated['id'], id);
      expect(updated['content'], 'Updated');
      expect(updated['enabled'], 0);
    },
  );

  test(
    'provider needs a native credential, masks reads and stores no plaintext in SQLite',
    () async {
      const key = 'abc-private-secret-xyz';
      var formCalls = 0;
      editor = PlatformEditor(
        available: () => true,
        form: (_, _, message, fields) async {
          formCalls++;
          expect(fields.single.type, 'secret');
          expect(message, contains('https://example.invalid/v1'));
          return {'credential': key};
        },
      );
      final add = await editor.call(
        'providers.add',
        {
          'type': 'chat',
          'name': 'Example',
          'url': 'https://example.invalid/v1',
          'model': 'demo',
        },
        source: 'bot',
        robotId: 'me',
      );
      expect(add['ok'], true);
      expect(jsonEncode(add), isNot(contains(key)));
      final list = await editor.call(
        'providers.list',
        {},
        source: 'bot',
        robotId: 'me',
      );
      expect((list['providers'] as List).single['maskedKey'], 'abc******xyz');
      expect(formCalls, 1);
      expect(PlatformEditor.maskKey('short'), '********');
      expect(
        jsonEncode(
          await sqlite.execute(
            "SELECT value FROM kv_store WHERE key='provider_list'",
          ),
        ),
        isNot(contains(key)),
      );
      final wrong = await editor.call(
        'providers.update',
        {'type': 'chat', 'id': add['id'], 'url': 'https://other.invalid/v1'},
        source: 'bot',
        robotId: 'me',
      );
      expect(wrong['ok'], false);
      expect(
        (await db.queryChatProviders()).single['base_url'],
        'https://example.invalid/v1',
      );
      expect(
        (await editor.call('providers.update', {
          'type': 'chat',
          'id': add['id'],
          'key': key,
        }, source: 'plugin'))['ok'],
        false,
      );
    },
  );

  test(
    'generic requests accept typed inputs and reject secret fields',
    () async {
      var count = 0;
      editor = PlatformEditor(
        available: () => true,
        form: (_, _, message, fields) async {
          count++;
          expect(message, contains('不要在这里输入密码'));
          expect(fields.single.options, ['A', 'B']);
          return {
            'choices': ['B'],
          };
        },
      );
      final result = await editor.call('user.request', {
        'title': 'Question',
        'message': 'Choose',
        'fields': [
          {
            'id': 'choices',
            'label': 'Items',
            'type': 'multi',
            'options': ['A', 'B'],
          },
        ],
      }, source: 'plugin');
      expect(result['values'], {
        'choices': ['B'],
      });
      expect(
        (await editor.call('user.request', {
          'title': 'Question',
          'message': 'Choose',
          'fields': [
            {'id': 'secret', 'label': 'Secret', 'type': 'secret'},
          ],
        }, source: 'bot'))['ok'],
        false,
      );
      expect(count, 1);
    },
  );

  test(
    'sticker state, paused tasks and proactive settings are honored',
    () async {
      await db.insertSticker({
        'id': 's',
        'emotion': 'happy',
        'file_path': '/unused',
        'created_at': 1,
      });
      expect(
        (await editor.call('stickers.update', {
          'id': 's',
          'enabled': false,
          'category': 'joy',
        }, source: 'plugin'))['ok'],
        true,
      );
      expect(await db.queryStickers(), isEmpty);
      expect(
        (await db.queryStickers(includeDisabled: true)).single['emotion'],
        'joy',
      );
      final args = {
        'title': 'Reminder',
        'runAt': '2099-01-01T10:00:00',
        'enabled': false,
      };
      expect(
        (await editor.call(
          'tasks.add',
          args,
          robotId: 'me',
          source: 'bot',
        ))['ok'],
        true,
      );
      expect(
        (await editor.call(
          'tasks.add',
          args,
          robotId: 'me',
          source: 'bot',
        ))['duplicate'],
        true,
      );
      expect((await db.querySchedules('me')).single['status'], 'paused');
      expect(
        await db.dueFutureTasks(DateTime(2100).millisecondsSinceEpoch),
        isEmpty,
      );
      expect(
        (await editor.call('proactive.get', {}, source: 'plugin'))['enabled'],
        true,
      );
      expect(
        (await editor.call('proactive.update', {
          'enabled': false,
        }, source: 'plugin'))['enabled'],
        false,
      );
      expect(await db.getKV('proactive_reply'), 'false');
      expect(
        (await editor.call('proactive.update', {
          'enabled': true,
          'minMinutes': 100,
          'maxMinutes': 120,
        }, source: 'plugin'))['ok'],
        true,
      );
      final active = await editor.call('proactive.get', {}, source: 'plugin');
      expect(active, {
        'ok': true,
        'enabled': true,
        'minMinutes': 100,
        'maxMinutes': 120,
      });
    },
  );

  test('new MCP tools stay disabled on discovery and later refresh', () async {
    final added = await editor.call('mcp.add', {
      'name': 'Example',
      'url': 'https://example.invalid/mcp',
    }, source: 'plugin');
    expect(added['ok'], true);
    final id = added['id'] as String;
    await db.saveMcpTools(id, [
      {'name': 'one'},
    ]);
    expect((await db.queryMcpTools(id)).single['enabled'], 0);
    expect(
      (await editor.call('mcp.tool', {
        'id': id,
        'toolId': 'mcp_tool_${id}_one',
        'enabled': true,
      }, source: 'plugin'))['ok'],
      true,
    );
    await db.saveMcpTools(id, [
      {'name': 'one'},
      {'name': 'two'},
    ]);
    expect(
      {
        for (final tool in await db.queryMcpTools(id))
          tool['name']: tool['enabled'],
      },
      {'one': 1, 'two': 0},
    );
  });
}
