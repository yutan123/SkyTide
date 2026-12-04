import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/chat_provider_cache.dart';
import 'package:skytide/db.dart';
import 'package:skytide/plugin_bot_daily_data.dart';
import 'package:skytide/reply_display_metadata.dart';
import 'package:skytide/reply_usage.dart';

import 'support/sqlite_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('cache zero is preserved; incomplete totals stay unknown', () {
    final usage = ReplyUsage()
      ..add(
        ChatProviderCache.deepSeek,
        {
          'prompt_tokens': 40,
          'completion_tokens': 10,
          'total_tokens': 50,
          'prompt_cache_hit_tokens': 0,
          'prompt_cache_miss_tokens': 40,
        },
        '',
        '',
      );
    expect(usage.toJson()['cacheHitTokens'], 0);
    expect(usage.toJson()['cacheMissTokens'], 40);
    expect(usage.toJson()['estimatedFields'], isEmpty);
    usage.add(ChatProviderCache.compatible, {}, 'prompt', 'reply');
    expect(usage.toJson()['requestCount'], 2);
    expect(usage.toJson()['cacheHitTokens'], isNull);
    expect(
      usage.toJson()['estimatedFields'],
      unorderedEquals(['inputTokens', 'outputTokens', 'totalTokens']),
    );
  });

  test('separate input/cache fields are not double counted', () {
    final usage = ReplyUsage()
      ..add(
        ChatProviderCache.compatible,
        {
          'input_tokens': 3,
          'output_tokens': 2,
          'cache_read_input_tokens': 100,
          'cache_creation_input_tokens': 20,
        },
        '',
        '',
      );
    expect(usage.toJson()['inputTokens'], 123);
    expect(usage.toJson()['totalTokens'], 125);
    expect(usage.toJson()['cacheHitTokens'], 100);
    expect(usage.toJson()['cacheMissTokens'], 23);
    expect(usage.toJson()['cacheWriteTokens'], 20);
  });

  test('footers are single line and separate from the message', () {
    expect(ReplyDisplayMetadata.normalizeFooter(' Input\n2 '), (
      text: 'Input 2',
      color: null,
    ));
    expect(
      () => ReplyDisplayMetadata.normalizeFooter(List.filled(241, 'x').join()),
      throwsFormatException,
    );
    expect(ReplyDisplayMetadata.entries('{bad json'), isEmpty);
    const display =
        '{"footers":["legacy",5,{"text":"custom","color":"#3978C5"},{"text":"fallback","color":"red"}]}';
    expect(
      ReplyDisplayMetadata.entries(display).map((e) => (e.index, e.text)),
      [
        (0, (text: 'legacy', color: null)),
        (2, (text: 'custom', color: '#3978C5')),
        (3, (text: 'fallback', color: null)),
      ],
    );
  });

  test('mixed footers keep plugin order and host owns web source identity', () {
    final web = ReplyFooterCard.parse(
      {
        'type': 'web',
        'entry': 'web/footer.html',
        'pluginId': 'spoofed',
        'width': 1000,
        'height': 100,
        'transparent': true,
        'data': {'tokens': 50},
      },
      sourceId: 'example.footer',
      sourceVersion: '1.0.0',
    )!;
    expect(web.pluginId, 'example.footer');
    expect(web.pluginVersion, '1.0.0');
    expect(web.width, 720);
    expect(web.height, 100);
    expect(web.transparent, isTrue);
    expect(jsonDecode(web.webData), {'tokens': 50});
    final display = jsonEncode({
      'footers': [
        'legacy',
        {'type': 'web', 'entry': '../bad.html'},
        {'type': 'card', 'title': '原生卡片', 'text': '内容'},
        web.json,
      ],
    });
    final entries = ReplyDisplayMetadata.entries(display).toList();
    expect(entries.map((item) => item.index), [0, 2, 3]);
    expect(entries[1].card?.title, '原生卡片');
    expect(entries[2].card?.isWeb, isTrue);
    for (final invalid in [
      '../footer.html',
      'https://x.test/web.html',
      'web/main.js',
    ]) {
      expect(
        () => ReplyFooterCard.parse(
          {'type': 'web', 'entry': invalid},
          sourceId: 'example.footer',
          sourceVersion: '1.0.0',
        ),
        throwsFormatException,
      );
    }
  });

  group('stored plugin data', () {
    final db = DBManager();
    late SqliteBridge sqlite;
    setUp(() async {
      sqlite = SqliteBridge();
      await sqlite.open();
    });
    tearDown(() => sqlite.close());

    test(
      'all segments can read tail usage, but only within the same bot',
      () async {
        await db.insertBot({'id': 'bot-a', 'name': '小天'});
        await db.insertBot({'id': 'bot-b', 'name': '小海'});
        for (final (id, bot, role, display) in [
          ('first', 'bot-a', 'assistant', null),
          (
            'last',
            'bot-a',
            'assistant',
            '{"usage":{"inputTokens":8},"footers":["8 tokens"]}',
          ),
          ('other', 'bot-b', 'assistant', null),
          ('user', 'bot-a', 'user', null),
        ]) {
          await db.insertChatMessage({
            'id': id,
            'bot_id': bot,
            'role': role,
            'type': 'text',
            'content': '原文',
            'timestamp': DateTime.now().millisecondsSinceEpoch,
            'reply_group_id': 'shared-group',
            ReplyDisplayMetadata.column: display,
          }, publishEvent: false);
        }
        expect(await db.getMessageReplyUsage('bot-a', 'first'), {
          'inputTokens': 8,
        });
        expect(await db.getMessageReplyUsage('bot-a', 'last'), {
          'inputTokens': 8,
        });
        expect(await db.getMessageReplyUsage('bot-b', 'last'), isNull);
        expect(await db.getMessageReplyUsage('bot-b', 'other'), isNull);
        expect(await db.getMessageReplyUsage('bot-a', 'user'), isNull);
      },
    );

    test(
      'daily reads respect local date and never generate missing data',
      () async {
        final now = DateTime(2026, 12, 3, 13);
        await db.insertBot({
          'id': 'bot-a',
          'name': '小天',
          'created_at': DateTime(2026, 12, 1, 23).millisecondsSinceEpoch,
        });
        Future<Object?> read(String method, {DateTime? at}) =>
            PluginBotDailyData.read('chat.$method', 'bot-a', now: at ?? now);
        expect(await read('getEncounterDays'), 3);
        expect(await read('getVitals'), isNull);
        expect(await read('getTodayQuote'), isNull);
        expect(await read('getTodayDiary'), isNull);
        expect(await db.getKV('bot_vitals_v1_bot-a'), isNull);

        await db.setKV('quote_text_bot-a_2026-12-3', '好好休息。');
        await db.upsertDiary(
          botId: 'bot-a',
          dateKey: '2026-12-03',
          content: '今天的事',
        );
        await db.setKV(
          'bot_vitals_v1_bot-a',
          jsonEncode({
            'last_hour': now.millisecondsSinceEpoch ~/ 3600000,
            'steps': 0,
            'sleep_history': [
              {
                'end': DateTime(2026, 12, 3, 7).millisecondsSinceEpoch,
                'minutes': 420,
              },
              {
                'end': DateTime(2026, 12, 2, 23).millisecondsSinceEpoch,
                'minutes': 60,
              },
            ],
            'mood': 5,
            'stress': 2,
            'heart': 68,
            'health': '健康',
          }),
        );
        expect(await read('getTodayQuote'), {
          'date': '2026-12-03',
          'text': '好好休息。',
        });
        expect(await read('getTodayDiary'), containsPair('content', '今天的事'));
        final vitals = await read('getVitals') as Map;
        expect(vitals['steps'], 0);
        expect(vitals['sleep'], containsPair('minutesToday', 420));
        expect(vitals['body'], containsPair('heartRateBpm', 68));
        final next = DateTime(2026, 12, 4, 1);
        expect(await read('getTodayQuote', at: next), isNull);
        expect(await read('getTodayDiary', at: next), isNull);
        expect(await read('getVitals', at: next), containsPair('steps', null));
      },
    );
  });
}
