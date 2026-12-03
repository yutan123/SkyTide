import 'builtin_generation_settings.dart';
import 'ai.dart';
import 'db.dart';
import 'daily_quote_output.dart';

/// Provides one locally cached quote per bot and local calendar day.
class DailyQuoteService {
  DailyQuoteService._();

  static final instance = DailyQuoteService._();
  final Map<String, Future<String>> _inFlight = <String, Future<String>>{};

  String _dateKey(DateTime value) =>
      '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

  Future<String> get(String botId, {DateTime? now}) async {
    if (botId.isEmpty) return _fallback;
    final day = now ?? DateTime.now();
    final key = '$botId:${_dateKey(day)}';
    return _inFlight.putIfAbsent(key, () async {
      try {
        final db = DBManager();
        final settings = await db.readPlainSettings([
          BuiltinGenerationSettings.dailyQuote,
          'quote_date_$botId',
          'quote_text_$botId',
        ]);
        final recent = settings['quote_text_$botId'];
        final date = settings['quote_date_$botId'];
        final legacyDate = '${day.year}-${day.month}-${day.day}';
        if (recent?.trim().isNotEmpty == true &&
            (date == legacyDate || date == _dateKey(day))) {
          return singleDailyQuote(recent!);
        }
        if (settings[BuiltinGenerationSettings.dailyQuote] == 'false') {
          return _recentOrFallback(botId, day, recent: recent);
        }
        try {
          final value = await AIManager().getDailyQuote(botId, now: day);
          return value.trim().isEmpty
              ? await _recentOrFallback(botId, day, recent: recent)
              : singleDailyQuote(value);
        } catch (_) {
          return _recentOrFallback(botId, day, recent: recent);
        }
      } finally {
        _inFlight.remove(key);
      }
    });
  }

  Future<String> _recentOrFallback(
    String botId,
    DateTime now, {
    String? recent,
  }) async {
    if (recent?.trim().isNotEmpty == true) return singleDailyQuote(recent!);
    final keys = [
      for (var offset = 0; offset <= 7; offset++)
        ..._historyKeys(botId, DateTime(now.year, now.month, now.day - offset)),
    ];
    final settings = await DBManager().readPlainSettings(keys);
    for (final key in keys) {
      final value = settings[key];
      if (value?.trim().isNotEmpty == true) return singleDailyQuote(value!);
    }
    return _fallback;
  }

  Iterable<String> _historyKeys(String id, DateTime day) sync* {
    yield 'quote_text_${id}_${_dateKey(day)}';
    final legacyDate = '${day.year}-${day.month}-${day.day}';
    if (legacyDate != _dateKey(day)) yield 'quote_text_${id}_$legacyDate';
  }

  static const String _fallback = '今天也要认真照顾自己。';
}
