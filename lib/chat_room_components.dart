import 'package:flutter/material.dart';

import 'android_selection_menu.dart';
import 'chat_look.dart';
import 'chat_look_widgets.dart';
import 'theme.dart';
import 'wallpaper_readability.dart';
import 'tide_appearance_surface.dart';
import 'tide_button_feedback.dart';
import 'tide_popover.dart';

/// The same expanded or collapsed thought bubble used in chat and previews.
class ChatThoughtBubble extends StatelessWidget {
  const ChatThoughtBubble({
    super.key,
    required this.content,
    required this.isExpanded,
    this.onTap,
    this.onLongPress,
  });

  final String content;
  final bool isExpanded;
  final VoidCallback? onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final fill = chatExtraColor(
      theme,
      ChatLookPart.thought,
      theme.usesMessagingLayout ? theme.surface : theme.bubbleAi,
    );
    final fg = chatExtraForeground(
      theme,
      ChatLookPart.thought,
      fill,
      theme.textWeak,
    );
    final size = chatExtraTextSize(
      theme,
      ChatLookPart.thought,
      theme.usesMessagingLayout ? 14 : 13,
    );
    return TideTapGesture(
      onTap: onTap,
      onLongPress: onLongPress,
      child: ChatExtraSurface(
        part: ChatLookPart.thought,
        constraints: BoxConstraints(
          maxWidth:
              MediaQuery.of(context).size.width *
              (theme.isWechat ? 0.70 : 0.75),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: 12,
          vertical: theme.usesMessagingLayout ? 9 : 8,
        ),
        decoration: BoxDecoration(
          color: fill,
          border: theme.usesMessagingLayout
              ? Border.all(
                  color: theme.textWeak.withValues(alpha: .12),
                  width: .5,
                )
              : null,
          borderRadius: BorderRadius.circular(
            theme.isWechat ? 6 : (theme.isQq ? 10 : 12),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '内心独白',
                  style: TextStyle(
                    fontSize: size,
                    color: fg,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  isExpanded
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down,
                  size: 20,
                  color: fg,
                ),
              ],
            ),
            if (isExpanded) ...[
              const SizedBox(height: 6),
              Text(
                content,
                style: TextStyle(
                  fontSize: size,
                  color: fg.withValues(alpha: 0.8),
                  height: 1.4,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A voice message surface; the host owns playback and duration discovery.
class SkyTideVoiceBubble extends StatelessWidget {
  const SkyTideVoiceBubble({
    super.key,
    required this.isUser,
    required this.duration,
    this.position = Duration.zero,
    this.playing = false,
    this.transcript = '',
    required this.onToggle,
    this.onSeek,
  });

  final bool isUser, playing;
  final Duration duration, position;
  final String transcript;
  final VoidCallback onToggle;
  final ValueChanged<Duration>? onSeek;

  String _formatAudioTime(Duration value) {
    final seconds = value.inSeconds;
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final knownDuration = duration.inMilliseconds > 0;
    final max = knownDuration ? duration.inMilliseconds.toDouble() : 1.0;
    final value = knownDuration
        ? position.inMilliseconds.clamp(0, max.toInt()).toDouble()
        : 0.0;
    final fill = chatExtraColor(
      theme,
      ChatLookPart.voice,
      isUser ? theme.primary : theme.buttonSecondary,
    );
    final foreground = chatExtraForeground(
      theme,
      ChatLookPart.voice,
      fill,
      isUser ? Colors.white : theme.textStrong,
    );
    final muted = foreground.withValues(alpha: .78);
    final width = (MediaQuery.sizeOf(context).width - 175).clamp(154.0, 245.0);
    final look = theme.chatLook;
    Widget timeLabel(String label) => Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: muted,
        fontSize: chatExtraTextSize(theme, ChatLookPart.voice, 11),
        fontFamily: 'TideFont',
      ),
    );

    return ChatExtraSurface(
      part: ChatLookPart.voice,
      constraints: BoxConstraints(minWidth: 154, maxWidth: width),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(7, 5, 8, 5),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 36,
                height: 36,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  tooltip: playing ? '暂停语音' : '播放语音',
                  onPressed: onToggle,
                  icon: Icon(
                    playing
                        ? Icons.pause_circle_filled_rounded
                        : Icons.play_circle_filled_rounded,
                    color: foreground,
                    size: 25,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Slider(
                      min: 0,
                      max: max,
                      value: value,
                      onChanged: !knownDuration || onSeek == null
                          ? null
                          : (v) => onSeek!(Duration(milliseconds: v.round())),
                      activeColor: foreground,
                      inactiveColor: muted,
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(child: timeLabel(_formatAudioTime(position))),
                        Flexible(
                          child: timeLabel(
                            knownDuration ? _formatAudioTime(duration) : '语音',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (transcript.trim().isNotEmpty) ...[
            Divider(height: 1, color: muted.withValues(alpha: 0.55)),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 5),
              child: Text(
                transcript.trim(),
                style: TextStyle(
                  color:
                      look.color(ChatLookColor.voiceTranscriptText) ??
                      foreground,
                  fontSize: look.voiceTranscriptTextSize,
                  height: look.size(ChatLookMetric.voiceTranscriptLineHeight),
                  fontWeight: look.voiceTranscriptBold ? FontWeight.w700 : null,
                  fontFamily: 'TideFont',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The SkyTide composer UI, independent of message/attachment side effects.
class SkyTideComposerIsland extends StatelessWidget {
  const SkyTideComposerIsland({
    super.key,
    this.controller,
    this.focusNode,
    this.hasSendContent = false,
    this.showEmojiPanel = false,
    this.isRecording = false,
    this.previews = const [],
    required this.onAddAttachment,
    required this.onToggleEmoji,
    required this.onSend,
    required this.onRecord,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool hasSendContent, showEmojiPanel, isRecording;
  final List<Widget> previews;
  final void Function(BuildContext) onAddAttachment;
  final VoidCallback onToggleEmoji, onSend;
  final VoidCallback? onRecord;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final fill = chatExtraColor(
      theme,
      ChatLookPart.composer,
      theme.surfaceVariant,
    );
    final fg = chatExtraForeground(
      theme,
      ChatLookPart.composer,
      fill,
      theme.textStrong,
    );
    final wallpaper =
        theme.hasGlobalBackground || LocalWallpaperReadability.of(context);
    return tideAppearanceSurface(
      context,
      'chat.input',
      ChatExtraSurface(
        part: ChatLookPart.composer,
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(27),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ...previews,
            Row(
              children: [
                TidePopoverAnchor(
                  builder: (triggerContext) => IconButton(
                    tooltip: '图片和文件',
                    onPressed: () => onAddAttachment(triggerContext),
                    icon: Icon(
                      Icons.add_rounded,
                      size: 26,
                      color: theme.chatLook.affects(ChatLookPart.composer)
                          ? fg
                          : theme.iconMuted,
                    ),
                  ),
                ),
                Expanded(
                  child: TextField(
                    contextMenuBuilder: androidTextContextMenu,
                    focusNode: focusNode,
                    controller: controller,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.newline,
                    style: TextStyle(
                      fontSize: chatExtraTextSize(
                        theme,
                        ChatLookPart.composer,
                        15,
                      ),
                      fontFamily: 'TideFont',
                      color: fg,
                    ),
                    decoration: InputDecoration(
                      hintText: '发消息...',
                      hintStyle: TextStyle(
                        color: wallpaper
                            ? (theme.chatLook.affects(ChatLookPart.composer)
                                  ? fg
                                  : wallpaperForeground(theme.textWeak, fill))
                            : theme.chatLook.affects(ChatLookPart.composer)
                            ? fg.withValues(alpha: .6)
                            : theme.textFaint,
                        fontSize: chatExtraTextSize(
                          theme,
                          ChatLookPart.composer,
                          14,
                        ),
                        fontFamily: 'TideFont',
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 10,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: showEmojiPanel ? '收起表情' : '表情',
                  onPressed: onToggleEmoji,
                  icon: Icon(
                    showEmojiPanel
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.emoji_emotions_outlined,
                    size: 23,
                    color: showEmojiPanel ? theme.primary : theme.iconMuted,
                  ),
                ),
                SizedBox(
                  width: 44,
                  height: 44,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(scale: animation, child: child),
                    ),
                    child: hasSendContent
                        ? IconButton(
                            key: const ValueKey('send'),
                            tooltip: '发送',
                            splashRadius: 22,
                            onPressed: onSend,
                            icon: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: theme.primary,
                              ),
                              child: const Icon(
                                Icons.arrow_upward_rounded,
                                size: 18,
                                color: Colors.white,
                              ),
                            ),
                          )
                        : IconButton(
                            key: const ValueKey('record'),
                            tooltip: isRecording ? '结束录音' : '录音',
                            onPressed: onRecord,
                            icon: Icon(
                              Icons.mic_rounded,
                              size: 22,
                              color: isRecording ? Colors.red : theme.iconMuted,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      paintFill: !theme.chatLook.affects(ChatLookPart.composer),
    );
  }
}

/// The attachment appearance, with the real file opener injected by the room.
class ChatFileBubble extends StatelessWidget {
  const ChatFileBubble({
    super.key,
    required this.documentName,
    required this.isUser,
    this.onTap,
  });

  final String documentName;
  final bool isUser;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final outgoing = isUser && !theme.isTelegram;
    final fill = chatExtraColor(
      theme,
      ChatLookPart.file,
      outgoing ? theme.primary : theme.buttonSecondary,
    );
    final foreground = chatExtraForeground(
      theme,
      ChatLookPart.file,
      fill,
      outgoing ? Colors.white : theme.textStrong,
    );
    final detail = chatExtraForeground(
      theme,
      ChatLookPart.file,
      fill,
      outgoing ? Colors.white70 : theme.textWeak,
    );
    final badgeColor = outgoing ? Colors.white : theme.primary;
    final ext = documentName.contains('.')
        ? documentName.split('.').last.toUpperCase()
        : '文件';
    return TideTapGesture(
      onTap: onTap,
      child: ChatExtraSurface(
        part: ChatLookPart.file,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: outgoing
                ? Colors.white.withValues(alpha: .28)
                : theme.border,
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (theme.usesMessagingLayout || constraints.maxWidth >= 72) ...[
                Container(
                  width: 38,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: outgoing ? .18 : .12),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.insert_drive_file_rounded,
                        size: 20,
                        color: badgeColor,
                      ),
                      Text(
                        ext,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 8,
                          fontWeight: FontWeight.w700,
                          color: badgeColor,
                          fontFamily: 'TideFont',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      documentName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: chatExtraTextSize(
                          theme,
                          ChatLookPart.file,
                          14,
                        ),
                        color: foreground,
                        fontFamily: 'TideFont',
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '文件附件 · 点击选择应用打开',
                      style: TextStyle(
                        fontSize: chatExtraTextSize(
                          theme,
                          ChatLookPart.file,
                          11,
                        ),
                        color: detail,
                        fontFamily: 'TideFont',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
