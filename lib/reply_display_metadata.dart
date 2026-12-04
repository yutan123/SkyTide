import 'dart:convert';

import 'plugin_package_files.dart';

typedef ReplyFooter = ({String text, String? color});

class ReplyFooterCard {
  ReplyFooterCard._(this.json);
  final Map<String, dynamic> json;

  bool get isWeb => json['type'] == 'web';
  String? get title => json['title'] as String?;
  String get text => json['text'] as String;
  String? get color => json['color'] as String?;
  double? get width => (json['width'] as num?)?.toDouble();
  double? get height => (json['height'] as num?)?.toDouble();
  bool get transparent => json['transparent'] == true;
  String get entry => json['entry'] as String;
  String get pluginId => json['pluginId'] as String;
  String get pluginVersion => json['pluginVersion'] as String;
  String get webData => jsonEncode(json['data']);

  static ReplyFooterCard? parse(
    Object? value, {
    String? sourceId,
    String? sourceVersion,
  }) {
    if (value is! Map || !{'card', 'web'}.contains(value['type'])) return null;
    final isWeb = value['type'] == 'web';
    String? clean(Object? input, int limit) {
      if (input == null) return null;
      if (input is! String || input.length > limit) {
        throw const FormatException('回复卡片文字无效');
      }
      final text = input
          .replaceAll(
            RegExp(r'[\x00-\x09\x0b-\x1f\x7f\u202a-\u202e\u2066-\u2069]'),
            ' ',
          )
          .trim();
      return text.isEmpty ? null : text;
    }

    num? size(String key, int min, int max) {
      final size = value[key];
      if (size == null) return null;
      if (size is! num || !size.isFinite || size <= 0) {
        throw const FormatException('回复卡片尺寸无效');
      }
      return size.clamp(min, max);
    }

    final text = clean(value['text'], isWeb ? 240 : 1600);
    final title = clean(value['title'], 120)?.replaceAll('\n', ' ');
    if (!isWeb && text == null && title == null) {
      throw const FormatException('回复卡片没有内容');
    }
    final width = size('width', 80, 720);
    final height = size('height', 48, 720);
    final color = ReplyDisplayMetadata.normalizeColor(value['color']);
    final fields = <String, dynamic>{
      'type': value['type'],
      if (title != null) 'title': title,
      'text': text ?? (isWeb ? '插件卡片暂不可用' : ''),
      if (color != null) 'color': color,
      if (width != null) 'width': width,
      if (height != null || isWeb) 'height': height ?? 160,
      if (value['transparent'] == true) 'transparent': true,
    };
    if (isWeb) {
      final rawEntry = value['entry'];
      final pluginId = sourceId ?? value['pluginId'];
      final version = sourceVersion ?? value['pluginVersion'];
      if (rawEntry is! String ||
          rawEntry.length > 240 ||
          pluginId is! String ||
          version is! String) {
        throw const FormatException('Web 页脚入口无效');
      }
      final entry = PluginPackageFiles.normalize(rawEntry);
      if (!RegExp(r'^[a-zA-Z0-9_./-]+[.]html$').hasMatch(entry)) {
        throw const FormatException('Web 页脚需要包内 .html 入口');
      }
      final data = value['data'];
      if (data != null && utf8.encode(jsonEncode(data)).length > 16 * 1024) {
        throw const FormatException('Web 页脚数据超过 16 KiB');
      }
      fields.addAll({
        'entry': entry,
        'pluginId': pluginId,
        'pluginVersion': version,
        if (data != null) 'data': data,
      });
    }
    return ReplyFooterCard._(Map.unmodifiable(fields));
  }
}

typedef ReplyFooterEntry = ({
  int index,
  ReplyFooter? text,
  ReplyFooterCard? card,
});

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

  static ReplyFooter? normalizeFooter(Object? value) {
    if (value == null) return null;
    final rawText = value is Map ? value['text'] : value;
    if (rawText is! String || rawText.length > 240) {
      throw const FormatException('回复页脚必须是最多 240 字符的纯文本');
    }
    final text = rawText
        .replaceAll(RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'), ' ')
        .trim();
    if (text.isEmpty) return null;
    return (
      text: text,
      color: normalizeColor(value is Map ? value['color'] : null),
    );
  }

  static String? normalizeColor(Object? color) =>
      color is String &&
          color.length == 7 &&
          RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(color)
      ? color
      : null;

  static Object encodeFooter(ReplyFooter footer) => footer.color == null
      ? footer.text
      : {'text': footer.text, 'color': footer.color};

  /// Keep the original list index so hidden/invalid entries cannot shift deletion.
  static Iterable<ReplyFooterEntry> entries(Object? value) sync* {
    final items = decode(value)['footers'];
    if (items is! List) return;
    for (final (index, item) in items.indexed) {
      try {
        final card = ReplyFooterCard.parse(item);
        final text = card == null ? normalizeFooter(item) : null;
        if (card != null || text != null) {
          yield (index: index, text: text, card: card);
        }
      } on FormatException {
        // Tolerate malformed entries in imported or historical data.
      }
    }
  }
}
