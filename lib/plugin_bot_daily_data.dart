import 'dart:convert';

import 'bot_encounter.dart';
import 'bot_vital_model.dart';
import 'bot_vital_signs_service.dart';
import 'daily_quote_output.dart';
import 'db.dart';

abstract final class PluginBotDailyData {
  static const methods = {
    'chat.getVitals',
    'chat.getEncounterDays',
    'chat.getTodayQuote',
    'chat.getTodayDiary',
  };

  static Future<Object?> read(
    String method,
    String botId, {
    DateTime? now,
  }) async {
    final local = (now ?? DateTime.now()).toLocal();
    final db = DBManager();
    final date = BotVitalSignsService.instance.day(local);
    switch (method) {
      case 'chat.getEncounterDays':
        final bot = await db.getBotById(botId);
        return bot == null ? null : botEncounterDays(bot['created_at'], local);
      case 'chat.getTodayQuote':
        final legacy = '${local.year}-${local.month}-${local.day}';
        final raw =
            await db.getKV('quote_text_${botId}_$date') ??
            (date == legacy
                ? null
                : await db.getKV('quote_text_${botId}_$legacy'));
        if (raw == null || raw.trim().isEmpty) return null;
        return {'date': date, 'text': singleDailyQuote(raw)};
      case 'chat.getTodayDiary':
        final row = await db.getDiary(botId, date);
        if (row == null) return null;
        return {
          'date': date,
          'content': row['content'],
          'createdAt': row['created_at'],
          'updatedAt': row['updated_at'],
        };
      case 'chat.getVitals':
        final raw = await db.getKV('bot_vitals_v1_$botId');
        if (raw == null) return null;
        final Object? state;
        try {
          state = jsonDecode(raw);
        } on FormatException {
          return null;
        }
        if (state is! Map) return null;
        final start = DateTime(
          local.year,
          local.month,
          local.day,
        ).millisecondsSinceEpoch;
        final end = DateTime(
          local.year,
          local.month,
          local.day + 1,
        ).millisecondsSinceEpoch;
        final sleeps = vitalList(state['sleep_history']).where(
          (entry) =>
              entry['end'] is num &&
              (entry['end'] as num) >= start &&
              (entry['end'] as num) < end &&
              entry['minutes'] is num,
        );
        final hour = state['last_hour'];
        final updated = hour is num ? hour.toInt() * 3600000 : null;
        final mood = state['mood'];
        return {
          'date': date,
          'updatedAt': updated,
          'sleep': {
            'isSleeping': state['sleep'] is Map,
            'minutesToday': sleeps.isEmpty
                ? null
                : sleeps.fold(
                    0,
                    (sum, entry) => sum + vitalInt(entry['minutes']),
                  ),
          },
          'mood': {
            'score': mood,
            'label': mood is num
                ? BotVitalSignsService.instance.moodName(mood)
                : null,
          },
          'stress': {'score': state['stress'], 'max': 10},
          'body': {
            'heightCm': state['height'],
            'weightKg': state['weight'],
            'temperatureC': state['temperature'],
            'heartRateBpm': state['heart'],
          },
          'steps': updated != null && updated >= start && updated < end
              ? state['steps']
              : null,
          'health': {
            'status': state['health'],
            'illness': state['illness'],
            'recoveryPercent': state['recovery'],
          },
        };
      default:
        throw ArgumentError.value(method, 'method');
    }
  }
}
