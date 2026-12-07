import 'dart:convert';

import 'package:flutter/material.dart';

import 'tide_glass_tuning.dart';

enum ChatLookPart {
  bubble('气泡', Icons.chat_bubble_outline),
  text('文字', Icons.text_fields_rounded),
  header('顶部栏', Icons.view_agenda_outlined),
  card('卡片', Icons.web_asset_outlined),
  image('图片', Icons.image_outlined),
  video('视频', Icons.videocam_outlined),
  thought('内心独白', Icons.psychology_outlined),
  voice('语音', Icons.mic_none_rounded),
  file('文件', Icons.insert_drive_file_outlined),
  composer('输入框浮岛', Icons.edit_outlined),
  avatar('头像', Icons.account_circle_outlined);

  const ChatLookPart(this.label, this.icon);
  final String label;
  final IconData icon;

  bool get isMedia => this == image || this == video;
  bool get supportsMaterial => this != text && this != avatar && !isMedia;

  List<ChatLookStyle> get styles => this == avatar
      ? const []
      : [
          if (this != text) ChatLookStyle.inherit,
          if (this != text && this != image) ChatLookStyle.flat,
          if (this != text) ...[ChatLookStyle.outline, ChatLookStyle.raised],
          if (isMedia) ...[ChatLookStyle.crop, ChatLookStyle.fit],
        ];
}

enum ChatLookMetric {
  bubbleWidth(ChatLookPart.bubble, '最大宽度 (%)', 75, 40, 85),
  bubbleRadius(ChatLookPart.bubble, '圆角', 16, 0, 36),
  bubblePadding(ChatLookPart.bubble, '内边距', 12, 4, 24),
  bubbleGap(ChatLookPart.bubble, '消息间距', 8, 0, 24),
  sideInset(ChatLookPart.bubble, '页面左右边距', 12, 4, 28),
  textSize(ChatLookPart.text, '字号', 14, 11, 28),
  textHeight(ChatLookPart.text, '行高', 1.5, 1.1, 2.2, .1),
  headerRadius(ChatLookPart.header, '圆角', 0, 0, 30),
  headerPadding(ChatLookPart.header, '上下内边距', 6, 2, 16),
  headerInset(ChatLookPart.header, '左右外边距', 0, 0, 24),
  headerTextSize(ChatLookPart.header, '标题字号', 17, 12, 25),
  cardWidth(ChatLookPart.card, '宽度 (%)', 100, 65, 100),
  cardRadius(ChatLookPart.card, '圆角', 16, 0, 32),
  cardPadding(ChatLookPart.card, '内边距', 14, 6, 22),
  cardGap(ChatLookPart.card, '底部间距', 8, 0, 24),
  imageScale(ChatLookPart.image, '大小 (%)', 100, 65, 145),
  imageRadius(ChatLookPart.image, '圆角', 12, 0, 32),
  imageGap(ChatLookPart.image, '底部间距', 0, 0, 24),
  videoScale(ChatLookPart.video, '大小 (%)', 100, 65, 140),
  videoRadius(ChatLookPart.video, '圆角', 18, 0, 32),
  videoGap(ChatLookPart.video, '底部间距', 8, 0, 24),
  thoughtRadius(ChatLookPart.thought, '圆角', 12, 0, 36),
  thoughtPadding(ChatLookPart.thought, '内边距', 10, 2, 20),
  thoughtTextSize(ChatLookPart.thought, '字号', 13, 10, 24),
  voiceRadius(ChatLookPart.voice, '圆角', 16, 0, 36),
  voicePadding(ChatLookPart.voice, '内边距', 7, 2, 20),
  voiceTextSize(ChatLookPart.voice, '字号', 11, 10, 24),
  voiceTranscriptTextSize(ChatLookPart.voice, '转写字号', 13, 10, 24),
  voiceTranscriptLineHeight(ChatLookPart.voice, '转写行高', 1.4, 1.1, 2, .1),
  fileRadius(ChatLookPart.file, '圆角', 14, 0, 36),
  filePadding(ChatLookPart.file, '内边距', 12, 2, 20),
  fileTextSize(ChatLookPart.file, '字号', 14, 10, 24),
  composerRadius(ChatLookPart.composer, '圆角', 27, 0, 36),
  composerPadding(ChatLookPart.composer, '内边距', 6, 2, 20),
  composerTextSize(ChatLookPart.composer, '字号', 15, 10, 24),
  avatarSize(ChatLookPart.avatar, '头像大小', 28, 18, 64),
  avatarRoundness(ChatLookPart.avatar, '圆润度 (%)', 100, 0, 100),
  avatarGap(ChatLookPart.avatar, '头像与消息间距', 4, 0, 20);

  const ChatLookMetric(
    this.part,
    this.label,
    this.initial,
    this.min,
    this.max, [
    this.step = 1,
  ]);
  final ChatLookPart part;
  final String label;
  final double initial, min, max, step;
}

enum ChatLookColor {
  outgoing(ChatLookPart.bubble, '我的气泡'),
  incoming(ChatLookPart.bubble, 'TA 的气泡'),
  outgoingText(ChatLookPart.text, '我的文字'),
  incomingText(ChatLookPart.text, 'TA 的文字'),
  header(ChatLookPart.header, '顶部栏颜色'),
  card(ChatLookPart.card, '卡片颜色'),
  image(ChatLookPart.image, '图片边框颜色'),
  video(ChatLookPart.video, '视频底色'),
  thought(ChatLookPart.thought, '背景颜色'),
  thoughtText(ChatLookPart.thought, '文字颜色'),
  voice(ChatLookPart.voice, '背景颜色'),
  voiceText(ChatLookPart.voice, '文字颜色'),
  voiceTranscriptText(ChatLookPart.voice, '转写文字颜色'),
  file(ChatLookPart.file, '背景颜色'),
  fileText(ChatLookPart.file, '文字颜色'),
  composer(ChatLookPart.composer, '背景颜色'),
  composerText(ChatLookPart.composer, '文字颜色');

  const ChatLookColor(this.part, this.label);
  final ChatLookPart part;
  final String label;
}

enum ChatLookMaterial {
  inherit('默认'),
  solid('实色'),
  frost('毛玻璃'),
  satin('磨砂玻璃'),
  liquid('液态玻璃');

  const ChatLookMaterial(this.label);
  final String label;

  bool get isFloatingHeader => this == frost || this == satin || this == liquid;

  bool get hasFloatingHeaderDefaults => this == liquid || this == satin;
}

enum ChatLookStyle {
  inherit('默认'),
  flat('平面'),
  outline('描边'),
  raised('悬浮'),
  crop('铺满裁切'),
  fit('完整显示');

  const ChatLookStyle(this.label);
  final String label;
}

enum ChatAvatarPosition {
  above('消息上方'),
  besideTop('侧边靠上'),
  besideCenter('侧边居中'),
  besideBottom('侧边靠下');

  const ChatAvatarPosition(this.label);
  final String label;
  bool get isBeside => this != above;
}

enum ChatAvatarVisibility {
  inherit('跟随普通设置'),
  show('显示头像'),
  hide('隐藏头像');

  const ChatAvatarVisibility(this.label);
  final String label;

  bool resolve(bool fallback) => switch (this) {
    inherit => fallback,
    show => true,
    hide => false,
  };
}

/// Sparse overrides: missing values always follow the shipped renderer.
class ChatLook {
  const ChatLook._(this._values);
  static const defaults = ChatLook._({});
  static const storageKey = 'skytide_chat_look';
  static const draftStorageKey = 'skytide_chat_look_draft';
  final Map<String, Object> _values;

  bool get isDefault => _values.isEmpty;
  bool affects(ChatLookPart part) => _values.keys.any(
    (key) => key.startsWith('${part.name}.') && key != _key(part, 'glass'),
  );
  static String _key(ChatLookPart part, String key) => '${part.name}.$key';
  double? metric(ChatLookMetric field) =>
      _values[_key(field.part, field.name)] as double?;
  double size(ChatLookMetric field, [double? fallback]) =>
      metric(field) ??
      fallback ??
      (material(ChatLookPart.header).hasFloatingHeaderDefaults
          ? switch (field) {
              ChatLookMetric.headerRadius => 22,
              ChatLookMetric.headerInset => 8,
              _ => field.initial,
            }
          : field.initial);
  Color? color(ChatLookColor field) {
    final value = _values[_key(field.part, field.name)] as int?;
    return value == null ? null : Color(value);
  }

  ChatLookMaterial material(ChatLookPart part) => ChatLookMaterial.values
      .byName(_values[_key(part, 'material')] as String? ?? 'inherit');
  TideGlassTuning? glassTuning(ChatLookPart part) =>
      _values[_key(part, 'glass')] as TideGlassTuning?;
  ChatLookStyle style(ChatLookPart part) => ChatLookStyle.values.byName(
    _values[_key(part, 'style')] as String? ?? 'inherit',
  );
  bool get bold => _values['text.bold'] == true;
  bool get voiceTranscriptBold => _values['voice.transcriptBold'] == true;

  ChatAvatarPosition get avatarPosition => ChatAvatarPosition.values.byName(
    _values['avatar.position'] as String? ?? ChatAvatarPosition.above.name,
  );
  ChatAvatarVisibility get avatarVisibility =>
      ChatAvatarVisibility.values.byName(
        _values['avatar.visibility'] as String? ??
            ChatAvatarVisibility.inherit.name,
      );

  double get voiceTranscriptTextSize =>
      metric(ChatLookMetric.voiceTranscriptTextSize) ??
      size(ChatLookMetric.voiceTextSize, 13);

  ChatLook _with(String key, Object? value) {
    final next = Map<String, Object>.of(_values);
    if (value == null) {
      next.remove(key);
    } else {
      next[key] = value;
    }
    return ChatLook._(Map.unmodifiable(next));
  }

  ChatLook withMetric(ChatLookMetric field, double? value) => _with(
    _key(field.part, field.name),
    value == null || !value.isFinite
        ? null
        : value.clamp(field.min, field.max).toDouble(),
  );
  ChatLook withColor(ChatLookColor field, Color? value) =>
      _with(_key(field.part, field.name), value?.toARGB32());
  ChatLook withMaterial(ChatLookPart part, ChatLookMaterial value) => _with(
    _key(part, 'material'),
    !part.supportsMaterial || value == ChatLookMaterial.inherit
        ? null
        : value.name,
  );
  ChatLook withGlassTuning(ChatLookPart part, TideGlassTuning? value) =>
      part.supportsMaterial
      ? _with(_key(part, 'glass'), value?.copyWith())
      : this;
  ChatLook withStyle(ChatLookPart part, ChatLookStyle value) => _with(
    _key(part, 'style'),
    !part.styles.contains(value) || value == ChatLookStyle.inherit
        ? null
        : value.name,
  );
  ChatLook withBold(bool value) => _with('text.bold', value ? true : null);
  ChatLook withVoiceTranscriptBold(bool value) =>
      _with('voice.transcriptBold', value ? true : null);
  ChatLook withAvatarPosition(ChatAvatarPosition value) => _with(
    'avatar.position',
    value == ChatAvatarPosition.above ? null : value.name,
  );
  ChatLook withAvatarVisibility(ChatAvatarVisibility value) => _with(
    'avatar.visibility',
    value == ChatAvatarVisibility.inherit ? null : value.name,
  );
  ChatLook resetPart(ChatLookPart part) => ChatLook._(
    Map.unmodifiable(
      Map<String, Object>.of(_values)
        ..removeWhere((key, _) => key.startsWith('${part.name}.')),
    ),
  );

  String encode() => jsonEncode({
    for (final key in _values.keys.toList()..sort())
      key: switch (_values[key]) {
        TideGlassTuning tuning => tuning.toJson(),
        final value => value,
      },
  });

  static ChatLook decode(String? raw) {
    if (raw == null || raw.length > 8192) return defaults;
    try {
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic>) return defaults;
      var result = defaults
          .withBold(data['text.bold'] == true)
          .withVoiceTranscriptBold(data['voice.transcriptBold'] == true);
      for (final field in ChatLookMetric.values) {
        final value = data[_key(field.part, field.name)];
        if (value is num) result = result.withMetric(field, value.toDouble());
      }
      for (final field in ChatLookColor.values) {
        final value = data[_key(field.part, field.name)];
        if (value is int && value >= 0 && value <= 0xffffffff) {
          result = result.withColor(field, Color(value));
        }
      }
      for (final part in ChatLookPart.values.where(
        (p) => p != ChatLookPart.text,
      )) {
        final glass = data[_key(part, 'glass')];
        if (glass is Map<String, dynamic>) {
          result = result.withGlassTuning(
            part,
            TideGlassTuning.fromJson(glass),
          );
        }
        for (final material in ChatLookMaterial.values) {
          if (material.name == data[_key(part, 'material')]) {
            result = result.withMaterial(part, material);
          }
        }
        for (final style in ChatLookStyle.values) {
          if (style.name == data[_key(part, 'style')]) {
            result = result.withStyle(part, style);
          }
        }
      }
      for (final position in ChatAvatarPosition.values) {
        if (position.name == data['avatar.position']) {
          result = result.withAvatarPosition(position);
        }
      }
      for (final visibility in ChatAvatarVisibility.values) {
        if (visibility.name == data['avatar.visibility']) {
          result = result.withAvatarVisibility(visibility);
        }
      }
      return result;
    } on FormatException {
      return defaults;
    }
  }
}
