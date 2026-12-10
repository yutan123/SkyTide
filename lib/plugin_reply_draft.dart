import 'assistant_markup.dart';

/// Immutable public text snapshot, deliberately excluding thought text,
/// provider data, user history and local media paths.
class PluginReplyDraft {
  PluginReplyDraft({
    required String botId,
    required List<String> messages,
    required bool hasMedia,
    required bool hasInnerThought,
  }) : this._(
         botId,
         List.unmodifiable(messages),
         hasMedia,
         hasInnerThought,
         false,
         false,
         false,
         false,
       );

  PluginReplyDraft._(
    this.botId,
    this.messages,
    this._hasMedia,
    this._hasInnerThought,
    this.hideInnerThought,
    this.hideMedia,
    this.rewritten,
    this.cancelled,
  );

  final String botId;
  final List<String> messages;
  final bool _hasMedia,
      _hasInnerThought,
      hideInnerThought,
      hideMedia,
      rewritten,
      cancelled;
  bool get hasMedia => _hasMedia && !hideMedia;
  bool get hasInnerThought => _hasInnerThought && !hideInnerThought;
  bool get suppressReply =>
      cancelled ||
      ((rewritten || hideInnerThought || hideMedia) &&
          messages.isEmpty &&
          !hasMedia &&
          !hasInnerThought);

  Map<String, dynamic> get payload => {
    'botId': botId,
    'messages': messages,
    'hasMedia': hasMedia,
    'hasInnerThought': hasInnerThought,
  };

  PluginReplyDraft apply(Object? result) {
    if (result == null || cancelled) return this;
    if (result is! Map ||
        (result.containsKey('botId') && result['botId'] != botId) ||
        (result.containsKey('cancel') && result['cancel'] is! bool) ||
        (result.containsKey('hideMedia') && result['hideMedia'] is! bool) ||
        (result.containsKey('hideInnerThought') &&
            result['hideInnerThought'] is! bool)) {
      throw const FormatException('无效的回复拦截结果');
    }
    final raw = result.containsKey('messages') ? result['messages'] : messages;
    if (raw is! List || raw.any((item) => item is! String)) {
      throw const FormatException('回复必须是字符串数组');
    }
    final changed =
        raw.length != messages.length ||
        Iterable<int>.generate(raw.length).any((i) => raw[i] != messages[i]);
    var next = messages;
    if (changed) {
      var total = 0;
      for (final item in raw.cast<String>()) {
        if (item.trim().isEmpty || item.length > 16000) {
          throw const FormatException('替换回复不能为空或超过 16000 字符');
        }
        total += item.length;
      }
      if (total > 64000) throw const FormatException('替换回复总长超过 64000 字符');
      next = List.unmodifiable(sanitizeAssistantSegments(raw.cast<String>()));
    }
    return PluginReplyDraft._(
      botId,
      next,
      _hasMedia,
      _hasInnerThought,
      hideInnerThought || result['hideInnerThought'] == true,
      hideMedia || result['hideMedia'] == true,
      rewritten || changed,
      result['cancel'] == true,
    );
  }
}
