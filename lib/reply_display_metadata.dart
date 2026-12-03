import 'dart:convert';

/// Stored beside a message, never in its content or notification body.
abstract final class ReplyDisplayMetadata {
  static const column = 'reply_display_json';

  static Map<String, dynamic> decode(Object? value) {
    if (value is! String) return const {};
    try {
      final result = jsonDecode(value);
      if (result is Map<String, dynamic>) return result;
    } on FormatException {
      // Invalid/legacy data must not prevent the message from rendering.
    }
    return const {};
  }

  static String? normalizeFooter(Object? value) {
    if (value == null) return null;
    if (value is! String || value.length > 240) {
      throw const FormatException('回复页脚必须是最多 240 字符的纯文本');
    }
    final text = value
        .replaceAll(RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'), ' ')
        .trim();
    return text.isEmpty ? null : text;
  }

  static List<String> footers(Object? value) {
    final items = decode(value)['footers'];
    if (items is! List) return const [];
    return items.whereType<String>().where((text) => text.isNotEmpty).toList();
  }
}
