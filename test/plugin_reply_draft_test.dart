import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/plugin_reply_draft.dart';

void main() {
  PluginReplyDraft draft() => PluginReplyDraft(
    botId: 'bot-a',
    messages: ['原文', '第二段'],
    hasMedia: true,
    hasInnerThought: true,
  );

  test('draft exposes only public text and attachment flags', () {
    expect(draft().payload, {
      'botId': 'bot-a',
      'messages': ['原文', '第二段'],
      'hasMedia': true,
      'hasInnerThought': true,
    });
    expect(() => draft().messages.add('越界修改'), throwsUnsupportedError);
  });

  test(
    'sequential plugins can edit, split and redact without restoring media',
    () {
      final changed = draft()
          .apply({
            'messages': [' 新正文 ', '补充一', '补充二'],
            'hideMedia': true,
            'hideInnerThought': true,
          })
          .apply({'hideMedia': false, 'hideInnerThought': false});
      expect(changed.messages, ['新正文', '补充一', '补充二']);
      expect(changed.rewritten, isTrue);
      expect(changed.hasMedia, isFalse);
      expect(changed.hasInnerThought, isFalse);
    },
  );

  test('remove all text independently and allow terminal cancellation', () {
    final mutedText = draft().apply({'messages': []});
    expect(mutedText.messages, isEmpty);
    expect(mutedText.hasMedia, isTrue);
    expect(mutedText.suppressReply, isFalse);
    expect(
      mutedText.apply({
        'hideMedia': true,
        'hideInnerThought': true,
      }).suppressReply,
      isTrue,
    );
    final cancelled = mutedText.apply({'cancel': true});
    expect(cancelled.suppressReply, isTrue);
    expect(
      cancelled.apply({
        'messages': ['恢复'],
      }),
      same(cancelled),
    );
  });

  test('accepts more than ten replacement messages in order', () {
    final messages = List.generate(32, (index) => 'part-$index');
    expect(draft().apply({'messages': messages}).messages, messages);
  });

  test('invalid edits do not modify the original', () {
    final input = draft();
    for (final edit in [
      {'botId': 'other'},
      {'cancel': 'true'},
      {
        'messages': [42],
      },
      {
        'messages': [' '],
      },
      {'messages': List.filled(5, 'a' * 16000)},
      {
        'messages': ['a' * 16001],
      },
    ]) {
      expect(() => input.apply(edit), throwsFormatException);
    }
    expect(input.messages, ['原文', '第二段']);
    expect(input.apply(input.payload).rewritten, isFalse);
  });
}
