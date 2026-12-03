import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/builtin_generation_settings.dart';
import 'package:skytide/daily_quote_service.dart';
import 'package:skytide/db.dart';

import 'support/sqlite_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'expired generation cannot publish quote or diary, even before takeover',
    () async {
      final sqlite = SqliteBridge();
      await sqlite.open();
      addTearDown(sqlite.close);
      final db = DBManager();
      const bot = 'bot';
      const date = '2026-12-04';
      await db.insertBot({'id': bot});
      const quoteJob = 'quote_$bot:$date';
      const diaryJob = 'diary_${bot}_$date';
      final expiredQuote = (await db.claimBackgroundJob(
        quoteJob,
        lease: Duration.zero,
      ))!;
      final expiredDiary = (await db.claimBackgroundJob(
        diaryJob,
        lease: Duration.zero,
      ))!;

      Future<bool> quote(String lease, String text) =>
          db.saveDailyQuote(bot, date, text, lease: lease);
      Future<bool> diary(String lease, String text) => db.saveGeneratedDiary(
        botId: bot,
        dateKey: date,
        content: text,
        lease: lease,
      );
      expect(await quote(expiredQuote, 'old'), isFalse);
      expect(await diary(expiredDiary, 'old'), isFalse);
      final quoteOwner = (await db.claimBackgroundJob(quoteJob))!;
      final diaryOwner = (await db.claimBackgroundJob(diaryJob))!;
      expect(await quote(quoteOwner, 'new'), isTrue);
      expect(await quote(expiredQuote, 'old'), isFalse);
      expect(await db.getKV('quote_text_${bot}_$date'), 'new');
      await db.upsertDiary(botId: bot, dateKey: date, content: 'manual');
      expect(await diary(diaryOwner, 'automatic'), isTrue);
      expect(await diary(expiredDiary, 'old'), isFalse);
      expect((await db.getDiary(bot, date))?['content'], 'manual');
    },
  );

  test(
    'older day cannot replace a newer quote even with a valid lease',
    () async {
      final sqlite = SqliteBridge();
      await sqlite.open();
      addTearDown(sqlite.close);
      final db = DBManager();
      await db.insertBot({'id': 'bot'});
      final first = (await db.claimBackgroundJob('quote_bot:2026-12-03'))!;
      final second = (await db.claimBackgroundJob('quote_bot:2026-12-04'))!;
      expect(
        await db.saveDailyQuote('bot', '2026-12-04', 'new', lease: second),
        isTrue,
      );
      expect(
        await db.saveDailyQuote('bot', '2026-12-03', 'old', lease: first),
        isFalse,
      );
      expect(await db.getKV('quote_text_bot'), 'new');
    },
  );

  test(
    'quote state and history are published together and respect disabling',
    () async {
      final sqlite = SqliteBridge();
      await sqlite.open();
      addTearDown(sqlite.close);
      final db = DBManager();
      await db.insertBot({'id': 'bot-test', 'name': 'Bot'});
      final today = (await db.claimBackgroundJob('quote_bot-test:2026-12-03'))!;
      expect(
        await db.saveDailyQuote(
          'bot-test',
          '2026-12-03',
          '今天的句子。',
          lease: today,
        ),
        isTrue,
      );
      final keys = [
        'quote_date_bot-test',
        'quote_text_bot-test',
        'quote_text_bot-test_2026-12-03',
      ];
      expect(await db.readPlainSettings(keys), {
        keys[0]: '2026-12-03',
        keys[1]: '今天的句子。',
        keys[2]: '今天的句子。',
      });
      await db.setKV(BuiltinGenerationSettings.dailyQuote, 'false');
      final tomorrow = (await db.claimBackgroundJob(
        'quote_bot-test:2026-12-04',
      ))!;
      expect(
        await db.saveDailyQuote(
          'bot-test',
          '2026-12-04',
          '晚到的生成结果。',
          lease: tomorrow,
        ),
        isFalse,
      );
      expect((await db.readPlainSettings(keys))[keys[0]], '2026-12-03');
    },
  );

  test(
    'an expired owner cannot release or cool down a successor lease',
    () async {
      final sqlite = SqliteBridge();
      await sqlite.open();
      addTearDown(sqlite.close);
      final db = DBManager();
      const key = 'stale_owner';
      final expired = (await db.claimBackgroundJob(key, lease: Duration.zero))!;
      final current = (await db.claimBackgroundJob(key))!;
      await db.releaseBackgroundJob(key, expired);
      await db.releaseBackgroundJob(
        key,
        expired,
        cooldown: const Duration(hours: 1),
      );
      expect(await db.getKV('job_lease_$key'), current);
      expect(await db.claimBackgroundJob(key), isNull);
      await db.releaseBackgroundJob(key, current);
      expect(await db.claimBackgroundJob(key), isNotNull);
    },
  );

  test(
    'same-day quote is returned without taking the generation lease',
    () async {
      final sqlite = SqliteBridge();
      await sqlite.open();
      addTearDown(sqlite.close);
      final db = DBManager();
      const bot = 'cached-quote-bot';
      const lease = 'quote_$bot:2026-12-03';
      await db.setKV('quote_date_$bot', '2026-12-3');
      await db.setKV('quote_text_$bot', '今天的句子。');
      final token = await db.claimBackgroundJob(lease);
      expect(token, isNotNull);

      final service = DailyQuoteService.instance;
      final now = DateTime(2026, 12, 3);
      expect(await service.get(bot, now: now), '今天的句子。');
      expect(await db.claimBackgroundJob(lease), isNull);
      await db.releaseBackgroundJob(lease, token!);
      expect(await service.get(bot, now: now), '今天的句子。');
    },
  );

  test(
    'disabled generation still reads legacy dates from local history',
    () async {
      final sqlite = SqliteBridge();
      await sqlite.open();
      addTearDown(sqlite.close);
      final db = DBManager();
      const bot = 'history-quote-bot';
      await db.setKV(BuiltinGenerationSettings.dailyQuote, 'false');
      await db.setKV('quote_text_${bot}_2026-12-2', '昨天的句子。');
      expect(
        await DailyQuoteService.instance.get(bot, now: DateTime(2026, 12, 3)),
        '昨天的句子。',
      );
    },
  );
}
