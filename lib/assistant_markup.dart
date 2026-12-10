/// Only the application's known control labels are reserved. Mixed bracket
/// styles do not turn an arbitrary bracketed word into a control label.
const _privateLabels = {
  'inner_thought',
  '内心独白',
  'think',
  'thinking',
  'analysis',
  'reasoning',
  'reasoning_content',
  'tool',
  'tool_call',
  'tool_calls',
  'tool_code',
  'tool_result',
  'function_call',
  '工具调用',
  '工具结果',
};
const _inlineLabels = {
  '你发送了一个表情包',
  '对方发送了一个表情包',
  '发消息',
  '发送消息',
  '正文',
  '回复正文',
  '最终回答',
  '工具调用开始',
  '工具调用结束',
  'choose_silence',
  '图片',
  '本轮图片',
  '视频编号',
  '文件',
  '语音',
  '视频',
  '说话人',
  '发送时间',
  '发送于',
  '现实时间',
  '现实时间附注',
  '心情',
  '记忆',
  '表情包类型',
  '贴纸类型',
  'sticker_type',
  'sticker-type',
  '表情包',
  '表情',
  '贴纸',
  '工具',
  '落子',
};
const _legacyImageNotes = [
  '（插件发送，仅供查看）',
  '(插件发送，仅供查看)',
  '（插件发送,仅供查看）',
  '(插件发送,仅供查看)',
];
const _bodyBoundaries = {'发消息', '发送消息', '正文', '回复正文', '最终回答'};
bool _toolBlock(String name) =>
    name.startsWith('tool') ||
    name.startsWith('dsml') ||
    name.startsWith('工具') ||
    name == 'function_call';

final _label = RegExp(
  r'([\[<【［＜])[^\S\n]*([/\\／]?)\s*('
  '(?:[|｜]?dsml[|｜]?[ \\t]*(?:tool_calls|invoke|parameter))|'
  '(?:${{..._privateLabels, ..._inlineLabels}.join('|')})'
  r')(?=[\s\[\]<>【】［］＜＞/:：=#,，\\／]|$)',
  caseSensitive: false,
);
final _tagEnd = RegExp(
  r'''(?:"[^"\r\n]*"|'[^'\r\n]*'|[^"'\[\]<>【】［］＜＞\r\n\x00])*[\]>】］＞]''',
);
final _shortClose = RegExp(r'[\[<［＜【][ \t]*[/\\／][ \t]*[\]>］＞】]');
final _backticks = RegExp(r'`{1,}');
final _candidate = RegExp(r'\\(?=[\[<【［＜]|$)|[\[<【［＜（(`]');

String _labelName(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[|｜\s]'), '');

bool _private(String name) =>
    _privateLabels.contains(name) || name.startsWith('dsml');

bool _isParameterizedMarker(String name, String attrs) {
  if (attrs.isEmpty) return false;
  if (name == 'tool_call' || name == '工具调用') {
    // "[tool_call name]" is a marker, not an opening payload block.
    return RegExp(r'^[\w.:-]+$').hasMatch(attrs) ||
        attrs.startsWith(':') ||
        attrs.startsWith('：');
  }
  return false;
}

bool _acceptsAttributes(String name, String attrs, bool closing) {
  if (attrs.isEmpty || attrs == '/') return true;
  if (closing) return false;
  if (_private(name)) {
    return _isParameterizedMarker(name, attrs) || attrs.contains('=');
  }
  if (name == '发送于') return true;
  if (name.endsWith('发送了一个表情包')) {
    return RegExp(r'^[,，]\s*表情包类型').hasMatch(attrs);
  }
  return RegExp(r'^[:：#=]').hasMatch(attrs);
}

bool _isPartial(String suffix) {
  if (_legacyImageNotes.any((note) => note.startsWith(suffix))) return true;
  if (suffix.startsWith('(') || suffix.startsWith('（')) return false;
  final value = suffix
      .substring(1)
      .trimLeft()
      .toLowerCase()
      .replaceFirst(RegExp(r'^[/\\／][ \t]*'), '');
  if (value.contains('\n') || value.contains('\x00')) return false;
  for (final prefix in ['|dsml|', 'dsml', '｜dsml｜']) {
    if (prefix.startsWith(value)) return true;
    if (value.startsWith(prefix)) {
      final name = value.substring(prefix.length).trimLeft();
      if ([
        'tool_calls',
        'invoke',
        'parameter',
      ].any((kind) => kind.startsWith(name))) {
        return true;
      }
    }
  }
  return [
    ..._privateLabels,
    ..._inlineLabels,
  ].any((name) => name.startsWith(value));
}

/// Drop control markers before they can become bubbles. Retain normal prose,
/// intentional inline/fenced code, and names we don't own. For a recognized
/// private opening, consume its payload through the corresponding close, even
/// if the model mixed bracket types or forgot the closing slash.
({String text, String? thought}) parseAssistantMarkup(
  String raw, {
  bool live = false,
}) {
  final visible = StringBuffer();
  final stack = <({String name, int body, bool thought})>[];
  String? thought;
  String? inlineMarker;
  var cursor = 0;
  while (cursor < raw.length) {
    final candidates = _candidate.allMatches(raw, cursor).iterator;
    final wireStart = candidates.moveNext()
        ? candidates.current.start
        : raw.length;
    if (stack.isEmpty) visible.write(raw.substring(cursor, wireStart));
    if (wireStart == raw.length) break;
    final start = raw[wireStart] == '\\' ? wireStart + 1 : wireStart;
    if (start == raw.length) {
      if (!live && stack.isEmpty) visible.write(raw[wireStart]);
      break;
    }
    cursor = start;

    if (raw[start] == '`' && stack.isEmpty) {
      final fence = _backticks.matchAsPrefix(raw, start)!.group(0)!;
      final end = raw.indexOf(fence, start + fence.length);
      if (end >= 0) {
        cursor = end + fence.length;
        visible.write(raw.substring(start, cursor));
        continue;
      }
      if (fence.length >= 3 || live) {
        if (fence.length >= 3) visible.write(raw.substring(start));
        break;
      }
    }

    String? note;
    for (final option in _legacyImageNotes) {
      if (raw.startsWith(option, start)) {
        note = option;
        break;
      }
    }
    if (note != null) {
      cursor += note.length;
      continue;
    }

    final shorthand = stack.isEmpty && inlineMarker == null
        ? null
        : _shortClose.matchAsPrefix(raw, start);
    final tag = _label.matchAsPrefix(raw, start);
    final end = tag == null ? null : _tagEnd.matchAsPrefix(raw, tag.end);
    if (shorthand != null || (tag != null && end != null)) {
      final name = shorthand != null
          ? (stack.isEmpty ? inlineMarker! : stack.last.name)
          : _labelName(tag!.group(3)!);
      final attrs = shorthand != null
          ? ''
          : raw.substring(tag!.end, end!.end - 1).trim();
      final closing = shorthand != null || tag!.group(2)!.isNotEmpty;
      if (_acceptsAttributes(name, attrs, closing)) {
        cursor = shorthand?.end ?? end!.end;
        // A model can omit the tool close and jump directly to its explicit
        // public-message marker. Resume only across tool blocks, not thought.
        if (!closing && attrs.isEmpty && _bodyBoundaries.contains(name)) {
          while (stack.isNotEmpty && _toolBlock(stack.last.name)) {
            stack.removeLast();
          }
        }
        if (stack.isEmpty && _inlineLabels.contains(name)) {
          inlineMarker = closing || attrs.endsWith('/') ? null : name;
        }
        final index = stack.lastIndexWhere((block) => block.name == name);
        final repeatedBracket =
            index >= 0 && attrs.isEmpty && '[【［'.contains(raw[start]);
        if (index >= 0 && (closing || repeatedBracket)) {
          final block = stack[index];
          if (block.thought && index == 0) {
            final body = parseAssistantMarkup(
              raw.substring(block.body, wireStart),
            ).text;
            if (body.isNotEmpty) thought = body;
          }
          stack.removeRange(index, stack.length);
        } else if (!closing &&
            _private(name) &&
            !attrs.endsWith('/') &&
            !_isParameterizedMarker(name, attrs)) {
          stack.add((
            name: name,
            body: cursor,
            thought: name == 'inner_thought' || name == '内心独白',
          ));
        }
        continue;
      }
    }

    // Do not emit a partial reserved opener a character at a time. At EOF,
    // drop recognizable truncated markers but keep ambiguous ordinary text.
    if (tag != null && end == null) {
      final tail = raw.substring(tag.end);
      final name = _labelName(tag.group(3)!);
      if (!RegExp(r'[\[\]<>【】［］＜＞\r\n\x00]').hasMatch(tail) &&
          (tail.isEmpty ||
              _private(name) ||
              name == '发送于' ||
              RegExp(r'^\s*[:：#=,，/]').hasMatch(tail))) {
        break;
      }
    }
    if (live && _isPartial(raw.substring(start))) break;
    if (stack.isEmpty) visible.write(raw.substring(wireStart, start + 1));
    cursor++;
  }
  return (text: visible.toString().trim(), thought: thought);
}

/// Keep the plugin's requested bubble boundaries while scanning blocks that
/// might have been split across them. NUL is not a visible chat character.
List<String> sanitizeAssistantSegments(List<String> messages) {
  final joined = messages
      .map((text) => text.replaceAll('\x00', ''))
      .join('\x00');
  return parseAssistantMarkup(joined).text
      .split('\x00')
      .map((text) => text.trim())
      .where((text) => text.isNotEmpty)
      .toList();
}
