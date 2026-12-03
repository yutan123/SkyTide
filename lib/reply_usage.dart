import 'chat_provider_cache.dart';
import 'db.dart' show estimateTokens;
import 'dart:convert';

String replyUsageInput(List<Map<String, dynamic>> messages) => messages
    .map((message) {
      final content = message['content'];
      final calls = message['tool_calls'];
      return '${content is String ? content : ''}${calls == null ? '' : jsonEncode(calls)}';
    })
    .join('\n');

/// Accumulates model responses, not plugin edits, TTS, or tool-side API calls.
class ReplyUsage {
  int _requests = 0;
  final _sums = <String, int>{};
  final _reported = <String, int>{};
  final _estimated = <String>{};

  void add(ChatProviderCache provider, Map usage, String input, String output) {
    int? count(Object? value) => value is int && value >= 0 ? value : null;
    final rawInput = count(usage['input_tokens']);
    final read = count(usage['cache_read_input_tokens']);
    final written = count(usage['cache_creation_input_tokens']);
    final separateCache =
        usage['prompt_tokens'] == null && (read != null || written != null);
    final inputCount =
        count(usage['prompt_tokens']) ??
        (rawInput == null
            ? null
            : rawInput + (separateCache ? (read ?? 0) + (written ?? 0) : 0));
    final outputCount =
        count(usage['completion_tokens']) ?? count(usage['output_tokens']);
    final totalCount = count(usage['total_tokens']);
    final inputValue = inputCount ?? estimateTokens(input);
    final outputValue = outputCount ?? estimateTokens(output);
    _requests++;
    void addField(String name, int? value, {bool estimated = false}) {
      if (value == null) return;
      _sums.update(name, (old) => old + value, ifAbsent: () => value);
      _reported.update(name, (old) => old + 1, ifAbsent: () => 1);
      if (estimated) _estimated.add(name);
    }

    addField('inputTokens', inputValue, estimated: inputCount == null);
    addField('outputTokens', outputValue, estimated: outputCount == null);
    addField(
      'totalTokens',
      totalCount ?? inputValue + outputValue,
      estimated:
          totalCount == null && (inputCount == null || outputCount == null),
    );
    final cache = provider.usage(usage);
    final promptDetails = usage['prompt_tokens_details'];
    final inputDetails = usage['input_tokens_details'];
    final inclusiveHit =
        count(promptDetails is Map ? promptDetails['cached_tokens'] : null) ??
        count(inputDetails is Map ? inputDetails['cached_tokens'] : null);
    final hit =
        count(usage['prompt_cache_hit_tokens']) ??
        cache.hit ??
        inclusiveHit ??
        read;
    addField('cacheHitTokens', hit);
    addField(
      'cacheMissTokens',
      count(usage['prompt_cache_miss_tokens']) ??
          (separateCache
              ? (rawInput == null ? null : rawInput + (written ?? 0))
              : inclusiveHit != null &&
                    inputCount != null &&
                    inclusiveHit <= inputCount
              ? inputCount - inclusiveHit
              : null),
    );
    addField(
      'cacheWriteTokens',
      cache.written ??
          written ??
          count(
            promptDetails is Map ? promptDetails['cache_write_tokens'] : null,
          ) ??
          count(
            inputDetails is Map ? inputDetails['cache_write_tokens'] : null,
          ),
    );
  }

  Map<String, Object?> toJson() => {
    'requestCount': _requests,
    for (final name in const [
      'inputTokens',
      'outputTokens',
      'totalTokens',
      'cacheHitTokens',
      'cacheMissTokens',
      'cacheWriteTokens',
    ])
      name: _reported[name] == _requests ? _sums[name] : null,
    'estimatedFields': _estimated.toList(),
  };
}
