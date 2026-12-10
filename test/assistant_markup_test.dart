import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/chat_content.dart';
import 'package:skytide/plugin_reply_draft.dart';

void main() {
  void checkStream(String raw, String body, {String? thought}) {
    expect(parseChatReply(raw).text, body, reason: raw);
    expect(parseChatReply(raw).innerThought, thought, reason: raw);
    for (final publicOnly in [false, true]) {
      final stream = ChatReplyStream(publicOnly: publicOnly);
      var seen = '';
      for (final rune in raw.runes) {
        seen += stream.add(String.fromCharCode(rune));
        expect(body.startsWith(seen), isTrue, reason: '$raw => $seen');
      }
      expect(seen + stream.finish(), body, reason: raw);
      expect(stream.content.innerThought, thought);
    }
  }

  test('mixed, repeated, shorthand and malformed thought delimiters', () {
    for (final (start, end) in [
      ('[inner_thought]', '</inner_thought>'),
      ('[inner_thought]', '[inner_thought]'),
      ('<inner_thought>', '[/inner_thought]'),
      ('[INNER_THOUGHT>', '[/INNER_THOUGHT]'),
      ('<inner_thought]', '[/inner_thought>'),
      ('[inner_thought]', '[/]'),
      ('[inner_thought]', '[/>'),
      ('<inner_thought>', '</>'),
      ('[inner_thought]', r'\</>'),
      ('［inner_thought＞', '＜／inner_thought］'),
    ]) {
      checkStream('之前。$start我好困。$end晚安。', '之前。晚安。', thought: '我好困。');
    }
  });

  test('tool protocol and legacy photo labels never become bubbles', () {
    for (final tag in [
      '[tool_code]\n</tool_code>',
      '[tool_code>hidden payload[/>',
      '<tool_result>secret[tool_result]',
      '<|DSML|tool_calls><|DSML|invoke name="test">payload</|DSML|invoke></|DSML|tool_calls>',
      '[/tool_code>',
      '[tool_call send_sticker]',
      '[发消息]',
      '[图片]（插件发送，仅供查看）',
      '<图片#2]（插件发送，仅供查看）',
      '[图片#2] (插件发送，仅供查看)',
    ]) {
      checkStream('之前。$tag晚安。', tag.contains('] (') ? '之前。 晚安。' : '之前。晚安。');
    }
    checkStream('之前。[tool_code>没有闭合的参数', '之前。');
    checkStream('之前。[/tool_code', '之前。');
    checkStream('之前。[tool_code]隐藏参数[发消息]晚安。', '之前。晚安。');
    checkStream('之前。[发消息>晚安。[/>', '之前。晚安。');
    checkStream('之前。[发送于 2026-12-10 16:00]晚安。', '之前。晚安。');
    checkStream('之前。<tool><tool>隐藏一</tool>隐藏二</tool>晚安。', '之前。晚安。');
  });

  test('preserves ordinary brackets, code and JSON', () {
    for (final raw in [
      '普通[提醒]、［好了］、数组 [] 和 2 < 3。',
      r'普通 \[引用] 保持原样。',
      '这里说的是 [tool_code_example]。',
      '例子是 `[tool_code]demo</tool_code>`。',
      '{"message":"正常的 JSON"}',
      '代码如下：\n```dart\nfinal x = "[tool_code]";\n```',
    ]) {
      checkStream(raw, raw);
    }
  });

  test('plugin rewrites are sanitized before later plugins or publication', () {
    final original = PluginReplyDraft(
      botId: 'bot',
      messages: ['原文'],
      hasMedia: false,
      hasInnerThought: false,
    );
    final rewrite = original.apply({
      'messages': [
        '之前。',
        '[tool_code]',
        '隐藏参数',
        '</tool_code>',
        '[发消息]',
        '晚安。',
      ],
    });
    expect(rewrite.payload['messages'], ['之前。', '晚安。']);
    expect(
      original.apply({
        'messages': ['[发消息]'],
      }).suppressReply,
      isTrue,
    );
  });
}
