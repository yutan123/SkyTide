import 'dart:math' as math;

import 'package:flutter/material.dart';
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
    _previewTheme.configureChatLookPreview(theme, look);
    return PopScope(
      canPop: !_saving,
      child: TideBackground(
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          backgroundColor: Colors.transparent,
          appBar: tidePageHeader(context, title: '自定义聊天室'),
          body: SafeArea(
            top: false,
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: LayoutBuilder(
                  builder: (context, constraints) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                        child: Row(
                          children: [
                            const Icon(Icons.visibility_outlined, size: 17),
                            const SizedBox(width: 6),
                            const Expanded(child: Text('实时预览 · SkyTide')),
                            TextButton(
                              onPressed: _saving || look.isDefault
                                  ? null
                                  : () => _edit(ChatLook.defaults),
                              child: const Text('恢复默认'),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: SkyTideThemeProvider(
                          theme: _previewTheme,
                          child: SizedBox(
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
                            return ChoiceChip(
                              key: ValueKey(part),
                              avatar: Icon(part.icon, size: 16),
                              label: Text(part.label),
                              selected: _part == part,
                              onSelected: _saving
                                  ? null
                                  : (_) => setState(() => _part = part),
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
                                          values: [
                                            ChatLookStyle.inherit,
                                            ChatLookStyle.flat,
                                            ChatLookStyle.outline,
                                            ChatLookStyle.raised,
                                            if (_part == ChatLookPart.image ||
                                                _part ==
                                                    ChatLookPart.video) ...[
                                              ChatLookStyle.crop,
                                              ChatLookStyle.fit,
                                            ],
                                          ],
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
  );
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
        Wrap(
          spacing: 6,
          children: [
            for (final v in values)
              ChoiceChip(
                label: Text(label(v)),
                selected: selected == v,
                onSelected: (_) => onChanged(v),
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
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 4,
          children: [
            for (final color in _palette)
              IconButton(
                tooltip: '#${_rgb(color)}',
                onPressed: () => setState(() => _hex.text = _rgb(color)),
                icon: Icon(
                  _value == color ? Icons.check_circle : Icons.circle,
                  color: color,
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
  static const _sample = AssetImage('assets/images/launch_jellyfish.png');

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
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: TideBackground(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (!theme.hasGlobalBackground) const DefaultChatBackground(),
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
                          '小潮',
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
                      final width = math.max(
                        0.0,
                        math.min(
                          constraints.maxWidth - inset * 2,
                          constraints.maxWidth *
                              look.size(ChatLookMetric.bubbleWidth) /
                              100,
                        ),
                      );
                      Widget row(Widget child, {bool outgoing = false}) =>
                          Align(
                            alignment: outgoing
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: width),
                              child: Padding(
                                padding: EdgeInsets.only(
                                  bottom: look.size(ChatLookMetric.bubbleGap),
                                ),
                                child: child,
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
                              ),
                            ),
                            outgoing: outgoing,
                          );
                      return SingleChildScrollView(
                        key: ValueKey(part),
                        padding: EdgeInsets.fromLTRB(inset, 8, inset, 8),
                        child: IgnorePointer(
                          child: Column(
                            children: [
                              switch (part) {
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
                                      image: _sample,
                                      ratio: 1.48,
                                    ),
                                  ),
                                ),
                                ChatLookPart.video => row(
                                  const ChatVideoThumbnail(poster: _sample),
                                ),
                                _ => bubble('一起去看海吗？今天的风正好。'),
                              },
                              bubble('好啊，等潮水退一点就出发。', outgoing: true),
                            ],
                          ),
                        ),
                      );
                    },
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
