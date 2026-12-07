class ChatReplyContent {
  const ChatReplyContent(this.text, {this.innerThought});
  final String text;
  final String? innerThought;
}

// Match task-planning openings with response-planning cues, not all English.
const _planningOpenings = [
  'given the ',
  'considering the ',
  'need to ',
  'i need to ',
  'we need to ',
  'let me ',
  'the user',
  'analysis:',
  'reasoning:',
  'thinking:',
  '分析：',
  '思考：',
  '用户的',
  '用户问',
  '我需要',
  '首先需要',
];

bool _isPlanning(String text) {
  final value = text.trimLeft().toLowerCase();
  if (!_planningOpenings.any(value.startsWith)) return false;
  final hasPlanning = RegExp(
    r'\b(?:appropriate|suitable|should|must|need to|how to|craft|generate|formulate|ensure|considering)\b|(?:需要|应该|应当|分析|考虑|如何)',
    caseSensitive: false,
  ).hasMatch(value);
  final hasMeta = RegExp(
    r'\b(?:the user|user.s (?:query|request|message)|persona|character|system prompt|instructions?|(?:appropriate|suitable) response|(?:craft|generate|formulate) (?:a |the )?(?:reply|response))\b|(?:用户.{0,12}(?:问|消息|意图|要求)|角色|系统指令|回复策略|输出格式)',
    caseSensitive: false,
  ).hasMatch(value);
  return hasPlanning && hasMeta;
}

String _replySource(String raw) => raw
    .replaceFirst(
      RegExp(
        r'^\s*(?:(?:data|event)\s*:\s*)?response\s*[:：]\s*',
        caseSensitive: false,
      ),
      '',
    )
    .replaceFirst(RegExp(r'^\s*\[心情\s*[:：][^\]\n]*\]\s*'), '')
    .trim();

/// Protocol metadata is model context, never visible chat text.
String stripChatMetadata(String raw) {
  var text = raw.replaceAll(
    RegExp(
      r'\[(?:(?:说话人\s*[:：]\s*(?:对方|你))[^\]]*|(?:你|对方)发送了一个表情包\s*[,，]\s*表情包类型\s*[:：]?[^\]]*|发送时间\s*[:：][^\]]*|(?:本轮)?图片\s*(?:#\s*\d+|[:：][^\]]*))\]',
    ),
    '',
  );
  // Hold a split opening anywhere in a cumulative stream, including mid-sentence.
  final start = text.lastIndexOf('[');
  if (start >= 0 && !text.substring(start).contains(']')) {
    final tail = text
        .substring(start)
        .replaceAll(RegExp(r'\s+'), '')
        .replaceAll(',', '，');
    const prefixes = [
      '[说话人：对方',
      '[说话人:对方',
      '[说话人：你',
      '[说话人:你',
      '[你发送了一个表情包，表情包类型',
      '[对方发送了一个表情包，表情包类型',
      '[发送时间',
      '[图片#',
      '[图片：',
      '[图片:',
      '[本轮图片#',
      '[本轮图片：',
      '[本轮图片:',
    ];
    if (prefixes.any(
      (prefix) => prefix.startsWith(tail) || tail.startsWith(prefix),
    )) {
      text = text.substring(0, start);
    }
  }
  return text;
}

final _sourceCodeOpening = RegExp(
  r'^```(?!text\b|plaintext\b)[a-z][\w+-]*[^\S\n]*\n',
  caseSensitive: false,
);

// Accept common model formatting mistakes without changing the prompt protocol.
const _thoughtOpening = r'(?:<inner_thought\b[^>]*>|\[inner_thought\s*\])';
const _thoughtClosing = r'(?:</inner_thought\s*>|\[/inner_thought\s*\])';
const _thoughtBlock = '$_thoughtOpening([\\s\\S]*?)$_thoughtClosing';
final _replyPrivateBlock = RegExp(
  '$_thoughtBlock|'
  r'<(think|analysis|reasoning|tool_call)\b[^>]*>[\s\S]*?</\2\s*>',
  caseSensitive: false,
);
final _unclosedReplyPrivateBlock = RegExp(
  r'(?:<(?:inner_thought|think|analysis|reasoning|tool_call)\b|\[inner_thought\s*\])[\s\S]*$',
  caseSensitive: false,
);

/// Parse one complete/cumulative reply. No state is shared between requests.
ChatReplyContent parseChatReply(String raw, {bool live = false}) {
  var text = _replySource(stripChatMetadata(raw));
  // Keep examples of internal tags inside a real source-code block intact.
  if (_sourceCodeOpening.hasMatch(text)) {
    return ChatReplyContent(text);
  }
  if (_isPlanning(text)) {
    // Require an explicit final boundary instead of guessing where prose ends.
    final boundary = RegExp(
      r'<inner_thought\b|\[inner_thought\s*\]|```(?:text|plaintext)?\s*\n|^(?:final(?: answer)?|answer|最终回答|正文)\s*[:：]\s*',
      caseSensitive: false,
      multiLine: true,
    ).firstMatch(text);
    if (boundary == null) return const ChatReplyContent('');
    text = text
        .substring(boundary.start)
        .replaceFirst(
          RegExp(
            r'^(?:final(?: answer)?|answer|最终回答|正文)\s*[:：]\s*',
            caseSensitive: false,
          ),
          '',
        );
  }
  // Unwrap presentation fences; keep actual source-code fences.
  final fence = RegExp(
    r'^```(?:text|plaintext)?\s*\n([\s\S]*?)\n```\s*$',
    caseSensitive: false,
  ).firstMatch(text);
  if (fence != null) text = fence.group(1)!;
  String? thought;
  text = text.replaceAllMapped(_replyPrivateBlock, (match) {
    final value = match.group(1)?.trim();
    if (value != null) {
      if (value.isNotEmpty && !_isPlanning(value)) thought = value;
    }
    return '';
  });
  text = text.replaceFirst(_unclosedReplyPrivateBlock, '');
  final bracketStart = text.lastIndexOf('[');
  if (bracketStart >= 0) {
    final suffix = text.substring(bracketStart).trimRight().toLowerCase();
    const opening = '[inner_thought';
    if (suffix == opening || (live && opening.startsWith(suffix))) {
      text = text.substring(0, bracketStart);
    }
  }
  final partialTag = RegExp(r'<[^>]*$').firstMatch(text);
  if (partialTag != null) {
    final suffix = partialTag.group(0)!.toLowerCase();
    if ([
      '<inner_thought',
      '<think',
      '<analysis',
      '<reasoning',
      '<tool_call',
    ].any((tag) => tag.startsWith(suffix))) {
      text = text.substring(0, partialTag.start);
    }
  }
  text = text.replaceAll(
    RegExp(r'<tool_call>[\s\S]*?</tool_call>', caseSensitive: false),
    '',
  );
  text = text.trim();
  if (_isPlanning(text)) {
    final finalReply = parseChatReply(text, live: live);
    return ChatReplyContent(
      finalReply.text,
      innerThought: thought ?? finalReply.innerThought,
    );
  }
  return ChatReplyContent(text, innerThought: thought);
}

String cleanChatContent(String value) => parseChatReply(value).text;

final _privateProgressBlock = RegExp(
  '$_thoughtOpening[\\s\\S]*?(?:$_thoughtClosing|\$)|'
  r'<(think|thinking|analysis|reasoning|tool_call)\b[^>]*>[\s\S]*?(?:</\1\s*>|$)',
  caseSensitive: false,
);
const _privateProgressLabels = [
  '思考过程',
  '思考',
  '分析过程',
  '分析',
  '推理过程',
  '推理',
  '内心独白',
  'reasoning',
  'thinking',
  'thought process',
  'analysis',
  'tool_call',
  'tool call',
];
final _privateProgressHeading = RegExp(
  '^\\s*(?:#{1,6}\\s*)?(?:${_privateProgressLabels.join('|')})\\s*[:：]',
  caseSensitive: false,
  multiLine: true,
);

bool _hasPartialPrivateProgress(String text) {
  final line = text
      .split('\n')
      .last
      .trim()
      .replaceFirst(RegExp(r'^#{1,6}\s*'), '');
  if (line.isNotEmpty &&
      _privateProgressLabels.any((label) => label.startsWith(line))) {
    return true;
  }
  final suffix = RegExp(r'(?:<[^>\s]*|\[[^\]\n]*)$').firstMatch(text)?.group(0);
  return suffix != null &&
      const [
        '<thinking',
        '<think',
        '<inner_thought',
        '<analysis',
        '<reasoning',
        '<tool_call',
        '[inner_thought',
        '[tool_call',
        '[choose_silence',
      ].any((tag) => tag.startsWith(suffix) || suffix.startsWith(tag));
}

/// Tool updates expose only public assistant content, never reasoning fields.
String visibleToolProgress(Object? content, {bool live = false}) {
  if (content is! String) return '';
  final visible = parseChatReply(
    content.replaceAll(_privateProgressBlock, ''),
    live: live,
  ).text;
  final private = _privateProgressHeading.firstMatch(visible);
  return (private == null ? visible : visible.substring(0, private.start))
      .replaceAll(
        RegExp(
          r'\[(?:tool_call\b[^\]\n]*|choose_silence)\]',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
}

/// Hold ambiguous openings before they reach the UI; ordinary text streams.
class ChatReplyStream {
  ChatReplyStream({this.publicOnly = false});

  final bool publicOnly;
  final _raw = StringBuffer();
  String _sent = '';
  ChatReplyContent get content => _parseContent();

  ChatReplyContent _parseContent({bool live = false}) {
    final raw = _raw.toString();
    final parsed = parseChatReply(raw, live: live);
    return publicOnly
        ? ChatReplyContent(
            visibleToolProgress(raw, live: live),
            innerThought: parsed.innerThought,
          )
        : parsed;
  }

  String add(String delta) {
    _raw.write(delta);
    final raw = _replySource(_raw.toString()).toLowerCase();
    if (publicOnly && _hasPartialPrivateProgress(raw)) return '';
    final visible = _parseContent(live: true).text;
    final lowerVisible = visible.toLowerCase();
    if (_planningOpenings.any(
          (prefix) =>
              prefix.startsWith(raw) ||
              raw.startsWith(prefix) ||
              prefix.startsWith(lowerVisible) ||
              lowerVisible.startsWith(prefix),
        ) ||
        '[心情'.startsWith(raw) ||
        raw.startsWith('[心情') ||
        (raw.startsWith('```') && !_sourceCodeOpening.hasMatch(raw)) ||
        (raw.length < 3 && '```'.startsWith(raw)) ||
        'response:'.startsWith(raw) ||
        raw.startsWith('response:') ||
        'data:'.startsWith(raw) ||
        raw.startsWith('data:') ||
        'event:'.startsWith(raw) ||
        raw.startsWith('event:'))
      return '';
    return _takeVisible(visible);
  }

  String finish() => _takeVisible(content.text);

  String _takeVisible(String visible) {
    if (!visible.startsWith(_sent)) return '';
    final delta = visible.substring(_sent.length);
    _sent = visible;
    return delta;
  }
}

/// Hides a trailing Chinese full stop from a displayed chat segment.
String hideTrailingChineseFullStop(String text) {
  final trimmed = text.trimRight();
  if (!trimmed.endsWith('。')) return text;
  final end = trimmed.length;
  // An open code fence can occur while a reply is streaming.
  if ('```'.allMatches(text).length.isOdd) return text;
  return text.replaceRange(end - 1, end, '');
}

List<String> splitChatReplySegments(String content, {bool live = false}) {
  // A partial opening fence should not attach to the preceding prose.
  final source = live
      ? content.replaceFirst(RegExp(r'(?<!`)`{1,2}$'), '')
      : content;
  final parts = <String>[];
  final prosePattern = RegExp(r'.*?[。！？!?…]+|.+$', multiLine: true);
  void addProse(String prose) {
    parts.addAll(
      prosePattern
          .allMatches(prose)
          .map((match) => match.group(0)!.trim())
          .where((part) => part.isNotEmpty),
    );
  }

  var offset = 0;
  for (final fence in RegExp(r'```[\s\S]*?(?:```|$)').allMatches(source)) {
    addProse(source.substring(offset, fence.start));
    parts.add(fence.group(0)!);
    offset = fence.end;
  }
  addProse(source.substring(offset));
  return parts.isEmpty && !live ? [content] : parts;
}
