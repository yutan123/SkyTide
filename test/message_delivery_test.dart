import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/db.dart';
import 'package:skytide/message_delivery_service.dart';

import 'support/sqlite_bridge.dart';
import 'package:skytide/ai.dart';
import 'package:skytide/chat_event_bus.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('durable plugin messages', () {
    const bot = 'delivery-bot';
    final db = DBManager();
    final delivery = MessageDeliveryService.instance;
    late SqliteBridge sqlite;
    setUp(() async {
      sqlite = SqliteBridge();
      await sqlite.open();
      await db.insertBot({'id': bot, 'name': 'Bot'});
      await db.setKV('unread_notifications', 'false');
    });
    tearDown(() async {
      await delivery.flushPluginMessages(bot);
      await sqlite.close();
    });

    Map<String, dynamic> message(String id) => {
      'id': id,
      'bot_id': bot,
      'role': 'assistant',
      'type': 'text',
      'content': id,
      'timestamp': 10,
    };

    test(
      'concurrent inserts wait for deferred reply, then drain once in order',
      () async {
        final started = Completer<void>();
        final complete = Completer<void>();
        final reply = delivery.afterReply(bot, () async {
          started.complete();
          await complete.future;
        }, deferDelivery: true);
        await started.future;
        await Future.wait([
          delivery.insertPluginMessage(message('one')),
          delivery.insertPluginMessage(message('two')),
          delivery.insertPluginMessage(message('one')),
          delivery.recoverPending(),
        ]);
        expect(await db.queryMessages(bot), isEmpty);
        expect((await delivery.pendingPluginMessage('two', bot))?['id'], 'two');
        complete.complete();
        await reply;
        await delivery.recoverPending();
        expect(await db.queryMessages(bot), isEmpty);
        await delivery.insert(message('reply'));
        await delivery.flushPluginMessages(bot);
        expect((await db.queryMessages(bot)).map((m) => m['id']), [
          'reply',
          'one',
          'two',
        ]);
      },
    );

    test(
      'startup recovers an orphan and skips a message already stored',
      () async {
        await delivery.insert(message('existing'));
        await db.setKV(
          'plugin_reply_queue_$bot',
          jsonEncode({
            'existing': message('existing'),
            'orphan': message('orphan'),
          }),
        );
        await db.setKV('plugin_reply_active_$bot', '{"old-engine":1}');
        await Future.wait([
          delivery.recoverPending(),
          delivery.recoverPending(),
        ]);
        expect((await db.queryMessages(bot)).map((m) => m['id']), [
          'existing',
          'orphan',
        ]);
        expect(await db.getKV('plugin_reply_queue_$bot'), '{}');
      },
    );
  });

  test(
    'cancellation token invokes callbacks once and supports late listeners',
    () {
      final token = AICancellationToken();
      var calls = 0;
      token.addOnCancel(() => calls++);
      token.cancel();
      token.cancel();
      token.addOnCancel(() => calls++);

      expect(token.isCancelled, isTrue);
      expect(calls, 2);
      expect(
        () => token.throwIfCancelled(),
        throwsA(isA<AICancelledException>()),
      );
    },
  );

  test('chat event bus delivers message identity and version', () async {
    const event = ChatEvent(
      type: ChatEventType.updated,
      botId: 'bot-1',
      messageId: 'message-1',
      version: 3,
      message: {'content': 'updated'},
    );
    final received = <ChatEvent>[];
    final subscription = ChatEventBus.instance.events.listen(received.add);
    addTearDown(subscription.cancel);

    ChatEventBus.instance.publish(event);
    await Future<void>.delayed(const Duration());

    expect(received, hasLength(1));
    expect(received.single.type, ChatEventType.updated);
    expect(received.single.botId, 'bot-1');
    expect(received.single.messageId, 'message-1');
    expect(received.single.version, 3);
    expect(received.single.message?['content'], 'updated');
  });
}
