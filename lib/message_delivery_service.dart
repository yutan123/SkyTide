import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'app_state.dart';
import 'package:flutter/foundation.dart';
import 'chat_event_bus.dart';
import 'db.dart';
import 'ops.dart';
import 'plugin_coordinator.dart';

/// Single entry point for messages that become visible outside the caller.
class MessageDeliveryService {
  MessageDeliveryService._();
  static final MessageDeliveryService instance = MessageDeliveryService._();

  final DBManager _db = DBManager();
  final _activeReplies = <String, int>{};
  final _releaseRequested = <String>{};
  final _deferredReplies = <String>{};
  final _awaitingNativeCommit = <String>{};

  final _owner =
      '${DateTime.now().microsecondsSinceEpoch}_${Random.secure().nextInt(1 << 32)}';
  final _heartbeats = <String, Timer>{};
  static const _leaseDuration = Duration(minutes: 2);

  String _queueKey(String id) => 'plugin_reply_queue_$id';
  String _ownersKey(String id) => 'plugin_reply_active_$id';
  Future<T> _locked<T>(String id, Future<T> Function() work) =>
      PluginCoordinator.locked('plugin-reply-delivery:$id', work);

  Future<Map<String, dynamic>?> pendingPluginMessage(
    String id,
    String botId,
  ) async {
    final row = (await _readQueue(botId))[id];
    return row?['bot_id'] == botId ? row : null;
  }

  Future<Map<String, Map<String, dynamic>>> _readQueue(String id) async {
    final raw = await _db.getKV(_queueKey(id));
    final record = jsonDecode(raw == null || raw.isEmpty ? '{}' : raw) as Map;
    return {
      for (final entry in record.entries)
        entry.key as String: Map<String, dynamic>.from(entry.value as Map),
    };
  }

  Future<Map<String, dynamic>> _readOwners(String id) async {
    final raw = await _db.getKV(_ownersKey(id));
    final owners = Map<String, dynamic>.from(
      jsonDecode(raw == null || raw.isEmpty ? '{}' : raw) as Map,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    return owners..removeWhere((_, expiry) => expiry is! num || expiry <= now);
  }

  Future<void> _renewOwner(String id) async {
    final owners = await _readOwners(id);
    owners[_owner] = DateTime.now().add(_leaseDuration).millisecondsSinceEpoch;
    await _db.setKV(_ownersKey(id), jsonEncode(owners));
  }

  void _startHeartbeat(String id) {
    _heartbeats.putIfAbsent(
      id,
      () => Timer.periodic(
        const Duration(seconds: 30),
        (_) => unawaited(
          _locked(id, () async {
            if (_heartbeats.containsKey(id)) await _renewOwner(id);
          }).catchError((Object error) {
            debugPrint('Plugin delivery lease renewal failed: $error');
          }),
        ),
      ),
    );
  }

  Future<void> insertPluginMessage(Map<String, dynamic> message) async {
    final botId = message['bot_id'] as String;
    await _locked(botId, () async {
      final owners = await _readOwners(botId);
      final queue = await _readQueue(botId);
      if (owners.isEmpty && queue.isEmpty) {
        await insert(message);
        return;
      }
      queue.putIfAbsent(message['id'] as String, () => Map.of(message));
      await _db.setKV(_queueKey(botId), jsonEncode(queue));
      if (owners.isEmpty) await _drainLocked(botId, queue);
    });
  }

  /// Keep tool receipts usable inside the turn, then publish after its reply.
  Future<T> afterReply<T>(
    String botId,
    Future<T> Function() work, {
    bool deferDelivery = false,
    bool awaitNativeCommit = false,
  }) async {
    await _locked(botId, () async {
      await _renewOwner(botId);
      _activeReplies[botId] = (_activeReplies[botId] ?? 0) + 1;
      if (deferDelivery || awaitNativeCommit) _deferredReplies.add(botId);
      if (awaitNativeCommit) _awaitingNativeCommit.add(botId);
      _startHeartbeat(botId);
    });
    try {
      return await work();
    } finally {
      try {
        await _locked(botId, () async {
          final remaining = (_activeReplies[botId] ?? 1) - 1;
          if (remaining > 0) {
            _activeReplies[botId] = remaining;
          } else {
            _activeReplies.remove(botId);
            if (!_deferredReplies.contains(botId) ||
                _releaseRequested.contains(botId)) {
              await _releaseLocked(botId);
            } else if (!_awaitingNativeCommit.contains(botId)) {
              _heartbeats.remove(botId)?.cancel();
            }
          }
        });
      } catch (error) {
        debugPrint('Plugin delivery release deferred: $error');
      }
    }
  }

  Future<void> flushPluginMessages(String botId) => _locked(botId, () async {
    if ((_activeReplies[botId] ?? 0) > 0) {
      _releaseRequested.add(botId);
      return;
    }
    await _releaseLocked(botId);
  });

  Future<void> _releaseLocked(String botId) async {
    _deferredReplies.remove(botId);
    _awaitingNativeCommit.remove(botId);
    _releaseRequested.remove(botId);
    _heartbeats.remove(botId)?.cancel();
    final owners = await _readOwners(botId);
    owners.remove(_owner);
    await _db.setKV(_ownersKey(botId), jsonEncode(owners));
    if (owners.isEmpty) await _drainLocked(botId, await _readQueue(botId));
  }

  /// Recover durable messages even if the user never opens another chat.
  /// A different engine's live reply lease prevents premature delivery.
  Future<void> recoverPending() async {
    final db = await _db.database;
    final keys = await db.query(
      'kv_store',
      columns: ['key'],
      where: "substr(key, 1, ?) = ? AND value != '{}'",
      whereArgs: ['plugin_reply_queue_'.length, 'plugin_reply_queue_'],
    );
    for (final row in keys) {
      final botId = (row['key'] as String).substring(
        'plugin_reply_queue_'.length,
      );
      try {
        await _locked(botId, () async {
          if (_heartbeats.containsKey(botId) ||
              (await _readOwners(botId)).isNotEmpty)
            return;
          if (await _db.getBotById(botId) == null) {
            await _db.setKV(_queueKey(botId), '{}');
            return;
          }
          await _drainLocked(botId, await _readQueue(botId));
        });
      } catch (error) {
        debugPrint('Plugin delivery recovery postponed: $error');
      }
    }
  }

  Future<void> _drainLocked(
    String botId,
    Map<String, Map<String, dynamic>> queue,
  ) async {
    try {
      if (queue.isNotEmpty) {
        final database = await _db.database;
        final latest = await database.rawQuery(
          'SELECT MAX(timestamp) AS latest FROM chat_history WHERE bot_id = ?',
          [botId],
        );
        var timestamp = DateTime.now().millisecondsSinceEpoch;
        final last = (latest.first['latest'] as num?)?.toInt() ?? 0;
        if (timestamp <= last) timestamp = last + 1;
        for (final entry in queue.entries.toList()) {
          final existing = await database.query(
            'chat_history',
            columns: ['id'],
            where: 'id = ? AND bot_id = ?',
            whereArgs: [entry.key, botId],
            limit: 1,
          );
          if (existing.isEmpty) {
            await insert({...entry.value, 'timestamp': timestamp++});
          }
          queue.remove(entry.key);
          await _db.setKV(_queueKey(botId), jsonEncode(queue));
        }
      }
    } catch (error) {
      debugPrint('Plugin delivery deferred for retry: $error');
    }
  }

  Future<void> insert(
    Map<String, dynamic> message, {
    bool notify = true,
  }) async {
    message = await _db.insertChatMessage(message, publishEvent: false);
    final botId = message['bot_id']?.toString();
    final messageId = message['id']?.toString();
    ChatEventBus.instance.publish(
      ChatEvent(
        type: ChatEventType.inserted,
        botId: botId,
        messageId: messageId,
        message: Map<String, dynamic>.from(message),
      ),
    );

    if (notify &&
        message['role'] == 'assistant' &&
        botId != null &&
        await _db.getKV('unread_notifications') != 'false' &&
        !AppState.isViewingChat(botId)) {
      final botName = (await _db.getBotData(botId))?['name']?.toString().trim();
      final title = botName != null && botName.isNotEmpty ? botName : '机器人';
      await OpsManager().showSystemNotification(
        id: messageId.hashCode,
        title: title,
        body: message['content']?.toString().trim().isEmpty == false
            ? message['content'].toString()
            : '$title 有一条新消息',
        botId: botId,
        messageId: messageId,
      );
    }
  }

  Future<void> markRead(String botId) async {
    await _db.markBotRead(botId);
  }

  Future<void> sendNotification({
    required String title,
    required String body,
    Map<String, dynamic>? payload,
  }) async {
    if (await _db.getKV('unread_notifications') == 'false') return;
    if (AppState.isViewingChat(payload?['bot_id']?.toString())) return;

    await OpsManager().showSystemNotification(
      id: DateTime.now().millisecondsSinceEpoch.hashCode,
      title: title,
      body: body,
      botId: payload?['bot_id']?.toString(),
      messageId: payload?['call_id']?.toString(),
    );
  }
}
