import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'tide_button_feedback.dart';
import 'package:flutter/services.dart';

import 'chat_image.dart';
import 'chat_look.dart';
import 'chat_look_widgets.dart';
import 'chat_video.dart';
import 'default_chat_background.dart';
import 'link_preview_cards.dart';
import 'link_preview_models.dart';
import 'theme.dart';
import 'tide_appearance_surface.dart';
import 'tide_glass_island.dart';
import 'ui_components.dart';

class ChatLookPage extends StatefulWidget {
  const ChatLookPage({super.key});

  @override
  State<ChatLookPage> createState() => _ChatLookPageState();
}

class _ChatLookPageState extends State<ChatLookPage> {
  final _previewTheme = TideTheme();
  ChatLook? _draft;
  ChatLookPart _part = ChatLookPart.bubble;
  bool _saving = false;
  int _previewRevision = 0;

  @override
  void dispose() {
    _previewTheme.dispose();
    super.dispose();
  }

  void _edit(ChatLook look) => setState(() => _draft = look);

  Future<void> _persist(
    TideTheme theme,
    ChatLook look, {
    required bool apply,
  }) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (apply) {
        await theme.applyChatLook(look);
        if (mounted) Navigator.pop(context, true);
      } else {
        await theme.saveChatLookDraft(look);
        if (!mounted) return;
        setState(() => _saving = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('已保存，未应用')));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(apply ? '应用自定义风格失败，请重试' : '保存自定义风格失败，请重试')),
        );
      }
    }
  }

  Future<void> _chooseColor(ChatLook look, ChatLookColor field) async {
    final value = await showDialog<({Color? color})>(
      context: context,
      builder: (_) =>
          _ChatLookColorDialog(title: field.label, initial: look.color(field)),
    );
    if (mounted && value != null) _edit(look.withColor(field, value.color));
  }

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final look = _draft ?? theme.savedChatLook;
    final reset = _saving || look.isDefault
        ? null
        : () => _edit(ChatLook.defaults);
    _previewTheme.configureChatLookPreview(theme, look);
    return PopScope(
      canPop: !_saving,
      child: TideBackground(
        child: TideIslandScaffold(
          resizeToAvoidBottomInset: false,
          header: tidePageHeader(
            context,
            title: '自定义聊天室',
            actions: [TextButton(onPressed: reset, child: const Text('恢复默认'))],
            islandAction: TideGlassIsland(
              onPressed: reset,
              child: Text(
                '恢复默认',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: MediaQuery.textScalerOf(
                  context,
                ).clamp(maxScaleFactor: 1.5),
                style: TextStyle(
                  color: reset == null ? theme.textFaint : theme.textStrong,
                  fontFamily: 'TideFont',
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          body: (topInset) => SafeArea(
            top: false,
            bottom: false,
            minimum: EdgeInsets.only(top: topInset),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: LayoutBuilder(
                  builder: (context, constraints) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: SkyTideThemeProvider(
                          theme: _previewTheme,
                          revision: ++_previewRevision,
                          child: SizedBox(
                            key: const ValueKey('chat-look-preview'),
                            height: (constraints.maxHeight * .43).clamp(
                              76.0,
                              280.0,
                            ),
                            child: _Preview(part: _part),
                          ),
                        ),
                      ),
                      SizedBox(
                        height: 52,
                        child: ListView.separated(
                          key: const ValueKey('chat-look-categories'),
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: ChatLookPart.values.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (context, index) {
                            final part = ChatLookPart.values[index];
                            return _LookOption(
                              key: ValueKey(part),
                              icon: part.icon,
                              label: part.label,
                              selected: _part == part,
                              onTap: _saving
                                  ? null
                                  : () => setState(() => _part = part),
                            );
                          },
                        ),
                      ),
                      Expanded(
                        child: AbsorbPointer(
                          absorbing: _saving,
                          child: ListView(
                            key: ValueKey('controls-${_part.name}'),
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                            children: [
                              FrostCard(
                                padding: const EdgeInsets.all(12),
                                child: Material(
                                  type: MaterialType.transparency,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${_part.label}设置',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          if (look.affects(_part))
                                            TextButton(
                                              onPressed: () =>
                                                  _edit(look.resetPart(_part)),
                                              child: const Text('重置此项'),
                                            ),
                                        ],
                                      ),
                                      for (final field
                                          in ChatLookMetric.values.where(
                                            (m) => m.part == _part,
                                          ))
                                        _MetricSlider(
                                          field: field,
                                          value: look.size(field),
                                          onChanged: (value) => _edit(
                                            look.withMetric(field, value),
                                          ),
                                        ),
                                      for (final field
                                          in ChatLookColor.values.where(
                                            (c) => c.part == _part,
                                          ))
                                        _ColorRow(
                                          field: field,
                                          value: look.color(field),
                                          onTap: () =>
                                              _chooseColor(look, field),
                                        ),
                                      if (_part == ChatLookPart.text)
                                        SwitchListTile(
                                          contentPadding: EdgeInsets.zero,
                                          title: const Text('加粗'),
                                          value: look.bold,
                                          onChanged: (value) =>
                                              _edit(look.withBold(value)),
                                        )
                                      else ...[
                                        if (_part.supportsMaterial)
                                          _Choices(
                                            title: '材质',
                                            values: ChatLookMaterial.values,
                                            label: (v) => v.label,
                                            selected: look.material(_part),
                                            onChanged: (v) => _edit(
                                              look.withMaterial(_part, v),
                                            ),
                                          ),
                                        _Choices(
                                          title: '样式',
                                          values: _part.styles,
                                          label: (v) => v.label,
                                          selected: look.style(_part),
                                          onChanged: (v) =>
                                              _edit(look.withStyle(_part, v)),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '仅保存不会改变当前风格，应用时自动切换到 SkyTide',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: theme.onBackgroundWeak,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 528),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(46),
                            ),
                            onPressed: _saving
                                ? null
                                : () => _persist(theme, look, apply: false),
                            child: const Text(
                              '仅保存',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(46),
                            ),
                            onPressed: _saving
                                ? null
                                : () => _persist(theme, look, apply: true),
                            child: Text(
                              _saving ? '正在处理…' : '应用到 SkyTide',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MetricSlider extends StatelessWidget {
  const _MetricSlider({
    required this.field,
    required this.value,
    required this.onChanged,
  });
  final ChatLookMetric field;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final label = value.toStringAsFixed(field.step < 1 ? 1 : 0);
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(field.label)),
            Text(label),
          ],
        ),
        Slider(
          key: ValueKey(field),
          min: field.min,
          max: field.max,
          divisions: ((field.max - field.min) / field.step).round(),
          value: value,
          label: label,
          semanticFormatterCallback: (v) =>
              '${field.label} ${v.toStringAsFixed(field.step < 1 ? 1 : 0)}',
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _ColorRow extends StatelessWidget {
  const _ColorRow({
    required this.field,
    required this.value,
    required this.onTap,
  });
  final ChatLookColor field;
  final Color? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(field.label),
    trailing: value == null
        ? const Text('跟随主题')
        : Icon(Icons.circle, color: value),
    onTap: onTap,
  ).withTidePress;
}

class _LookOption extends StatelessWidget {
  const _LookOption({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final radius = BorderRadius.circular(24);
    final foreground = selected
        ? theme.onBackgroundStrong
        : theme.onBackgroundWeak;
    return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: Semantics(
        button: true,
        selected: selected,
        enabled: onTap != null,
        child: Material(
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: selected
                  ? theme.primary
                  : theme.border.withValues(alpha: .7),
            ),
          ),
          color: selected
              ? Color.alphaBlend(
                  theme.primary.withValues(alpha: .20),
                  theme.surface,
                )
              : theme.surface.withValues(alpha: .70),
          child: TideInkButton(
            borderRadius: radius,
            onTap: onTap == null
                ? null
                : () {
                    TideHaptics.selection();
                    onTap!();
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null || selected) ...[
                    Icon(
                      icon ?? Icons.check_rounded,
                      size: 16,
                      color: selected ? theme.primary : foreground,
                    ),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      color: foreground,
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Choices<T> extends StatelessWidget {
  const _Choices({
    required this.title,
    required this.values,
    required this.label,
    required this.selected,
    required this.onChanged,
  });
  final String title;
  final List<T> values;
  final String Function(T) label;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final v in values)
              _LookOption(
                label: label(v),
                selected: selected == v,
                onTap: () => onChanged(v),
              ),
          ],
        ),
      ],
    ),
  );
}

class _ChatLookColorDialog extends StatefulWidget {
  const _ChatLookColorDialog({required this.title, required this.initial});
  final String title;
  final Color? initial;

  @override
  State<_ChatLookColorDialog> createState() => _ChatLookColorDialogState();
}

class _ChatLookColorDialogState extends State<_ChatLookColorDialog> {
  static const _palette = <Color>[
    Color(0xFF5FAF8A),
    Color(0xFF207C75),
    Color(0xFF31548A),
    Color(0xFF8B78BE),
    Color(0xFFE5C8D7),
    Color(0xFFF2D6AC),
    Color(0xFFF7F8FC),
    Color(0xFF232936),
    Color(0xFFB5E0CF),
    Color(0xFF68C5C0),
    Color(0xFFADE0F2),
    Color(0xFF538CE1),
    Color(0xFFC2B8F0),
    Color(0xFF60449E),
    Color(0xFFF3B2CC),
    Color(0xFFB34772),
    Color(0xFFF49B87),
    Color(0xFFAE4B3C),
    Color(0xFFFFCF6C),
    Color(0xFF8C622B),
    Color(0xFFE4E8EF),
    Color(0xFF64748B),
    Color(0xFFFFFFFF),
    Color(0xFF141822),
  ];
  late final _hex = TextEditingController(
    text: widget.initial == null ? '' : _rgb(widget.initial!),
  );

  static String _rgb(Color color) => (color.toARGB32() & 0xffffff)
      .toRadixString(16)
      .padLeft(6, '0')
      .toUpperCase();

  Color? get _value => _hex.text.length == 6
      ? Color(0xff000000 | int.parse(_hex.text, radix: 16))
      : null;

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TideAlertDialog(
    title: Text(widget.title),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 2,
          children: [
            for (final color in _palette)
              IconButton(
                tooltip: '#${_rgb(color)}',
                onPressed: () => setState(() => _hex.text = _rgb(color)),
                icon: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                    border: Border.all(
                      color: TideTheme.of(
                        context,
                      ).textStrong.withValues(alpha: .24),
                    ),
                  ),
                  child: _value == color
                      ? Icon(
                          Icons.check_rounded,
                          size: 16,
                          color: chatLookForeground(color),
                        )
                      : null,
                ),
              ),
          ],
        ),
        TextField(
          controller: _hex,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')),
          ],
          decoration: InputDecoration(
            labelText: '自定义颜色',
            prefixText: '#',
            hintText: 'RRGGBB',
            suffixIcon: _value == null
                ? null
                : Icon(Icons.circle, color: _value),
          ),
          maxLength: 6,
          onChanged: (_) => setState(() {}),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, (color: null as Color?)),
        child: const Text('跟随主题'),
      ),
      FilledButton(
        onPressed: _value == null
            ? null
            : () => Navigator.pop(context, (color: _value)),
        child: const Text('选用颜色'),
      ),
    ],
  );
}

class _Preview extends StatelessWidget {
  const _Preview({required this.part});

  final ChatLookPart part;
  static const _photo = AssetImage('assets/images/logo.png');
  static const _video = AssetImage('assets/images/launch_jellyfish.png');

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final look = theme.chatLook;
    final background =
        look.color(ChatLookColor.header) ??
        tideAppearanceFill(context, 'chat.header') ??
        theme.surfaceVariant;
    final headerFg = chatLookHeaderForeground(theme, background);
    final inset = look.size(ChatLookMetric.sideInset);
    Widget extra(
      ChatLookPart target,
      Color base,
      IconData icon,
      String label,
      String detail,
      double radius,
      double padding,
      double size,
    ) {
      final fill = chatExtraColor(theme, target, base);
      final fg = chatExtraForeground(theme, target, fill, theme.textStrong);
      return ChatExtraSurface(
        part: target,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(radius),
        ),
        padding: EdgeInsets.all(padding),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: fg, size: 22),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: fg,
                      fontSize: chatExtraTextSize(theme, target, size),
                    ),
                  ),
                  if (detail.isNotEmpty)
                    Text(
                      detail,
                      style: TextStyle(
                        color: fg.withValues(alpha: .8),
                        fontSize: chatExtraTextSize(theme, target, size),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: TideBackground(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!theme.hasGlobalBackground || !theme.isGlobalBackgroundReady)
              const DefaultChatBackground(illustrateGlass: true),
            Column(
              children: [
                SkyTideChatHeaderSurface(
                  background: background,
                  safeArea: false,
                  child: Row(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          Icons.arrow_back_ios_rounded,
                          size: 20,
                          color: headerFg,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          '小天',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: look.size(ChatLookMetric.headerTextSize),
                            fontWeight: FontWeight.w700,
                            fontFamily: 'TideFont',
                            color: headerFg,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          Icons.menu_rounded,
                          size: 20,
                          color: headerFg,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final width = chatLookMessageWidth(
                        look,
                        constraints.maxWidth,
                      );
                      Widget row(
                        Widget child, {
                        bool outgoing = false,
                        bool showWidth = false,
                        bool isMedia = false,
                      }) => Align(
                        alignment: outgoing
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: isMedia
                                ? math.min(width, constraints.maxHeight)
                                : width,
                          ),
                          child: Padding(
                            padding: EdgeInsets.only(
                              bottom: look.size(ChatLookMetric.bubbleGap),
                            ),
                            child: showWidth
                                ? _BubbleWidthGuide(width: width, child: child)
                                : child,
                          ),
                        ),
                      );
                      Widget bubble(String text, {bool outgoing = false}) =>
                          row(
                            SkyTideChatBubble(
                              outgoing: outgoing,
                              child: Text(
                                text,
                                style: chatLookMessageStyle(theme, outgoing),
                                textHeightBehavior:
                                    look.metric(ChatLookMetric.textHeight) ==
                                        null
                                    ? chatLookLegacyTextHeight
                                    : const TextHeightBehavior(),
                              ),
                            ),
                            outgoing: outgoing,
                            showWidth:
                                !outgoing &&
                                part == ChatLookPart.bubble &&
                                look.metric(ChatLookMetric.bubbleWidth) != null,
                          );
                      return SingleChildScrollView(
                        key: ValueKey(part),
                        padding: EdgeInsets.fromLTRB(inset, 8, inset, 8),
                        child: IgnorePointer(
                          child: Column(
                            children: [
                              switch (part) {
                                ChatLookPart.thought => row(
                                  extra(
                                    part,
                                    theme.bubbleAi,
                                    Icons.keyboard_arrow_up,
                                    '内心独白',
                                    '今天的天空真美。',
                                    12,
                                    10,
                                    13,
                                  ),
                                ),
                                ChatLookPart.voice => row(
                                  extra(
                                    part,
                                    theme.buttonSecondary,
                                    Icons.play_circle_filled_rounded,
                                    '━━━━━━  0:08',
                                    '',
                                    16,
                                    7,
                                    11,
                                  ),
                                ),
                                ChatLookPart.file => row(
                                  extra(
                                    part,
                                    theme.buttonSecondary,
                                    Icons.insert_drive_file_rounded,
                                    '旅行计划.pdf',
                                    '文件附件 · 点击打开',
                                    14,
                                    12,
                                    14,
                                  ),
                                ),
                                ChatLookPart.card => row(
                                  const WebLinkCard(
                                    data: LinkPreviewData(
                                      url: 'https://skytide.asia',
                                      title: '一起去看海',
                                      description: '聊天里的链接卡片',
                                      type: LinkType.web,
                                    ),
                                    isUser: false,
                                  ),
                                ),
                                ChatLookPart.image => row(
                                  Padding(
                                    padding: EdgeInsets.only(
                                      bottom: look.size(
                                        ChatLookMetric.imageGap,
                                      ),
                                    ),
                                    child: const ChatImageFrame(
                                      image: _photo,
                                      ratio: 1.48,
                                    ),
                                  ),
                                  isMedia: true,
                                ),
                                ChatLookPart.video => row(
                                  const ChatVideoThumbnail(poster: _video),
                                  isMedia: true,
                                ),
                                _ => const SizedBox.shrink(),
                              },
                              bubble('今天天气很好。天空很美！'),
                              bubble('是啊，和你一样。', outgoing: true),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (part == ChatLookPart.composer)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: extra(
                      part,
                      theme.surfaceVariant,
                      Icons.add_rounded,
                      '发消息...',
                      '',
                      27,
                      6,
                      15,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Short sample messages need not wrap at every maximum-width setting.
class _BubbleWidthGuide extends StatelessWidget {
  const _BubbleWidthGuide({required this.width, required this.child});

  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final color = TideTheme.of(context).onBackgroundWeak;
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          child,
          const SizedBox(height: 3),
          Semantics(
            label: '气泡最大宽度',
            child: ColoredBox(
              color: color.withValues(alpha: .45),
              child: const SizedBox(width: double.infinity, height: 1),
            ),
          ),
        ],
      ),
    );
  }
}
