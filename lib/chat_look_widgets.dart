import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'chat_look.dart';
import 'theme.dart';
import 'tide_liquid_glass.dart';

Color chatLookForeground(Color background) =>
    ThemeData.estimateBrightnessForColor(background) == Brightness.dark
    ? Colors.white
    : const Color(0xFF24212A);

bool chatLookLightHeader(TideTheme theme, Color background) =>
    theme.chatLook.color(ChatLookColor.header) == null
    ? background.computeLuminance() > .45
    : chatLookForeground(background) != Colors.white;

Color chatLookHeaderForeground(TideTheme theme, Color background) =>
    (theme.chatLook.color(ChatLookColor.header) == null
        ? theme.appearanceColor('textStrong')
        : null) ??
    (chatLookLightHeader(theme, background)
        ? const Color(0xFF24212A)
        : const Color(0xFFF5F2F7));

Color chatLookCardText(TideTheme theme, Color fallback, {bool muted = false}) {
  final color = theme.chatLook.color(ChatLookColor.card);
  if (color == null) return fallback;
  final foreground = chatLookForeground(color);
  return muted ? foreground.withValues(alpha: .72) : foreground;
}

Color chatLookBubbleColor(TideTheme theme, bool outgoing) =>
    theme.chatLook.color(
      outgoing ? ChatLookColor.outgoing : ChatLookColor.incoming,
    ) ??
    (outgoing
        ? theme.appearanceColor('bubbleUser') ?? theme.primary
        : theme.bubbleAi);

TextStyle chatLookMessageStyle(TideTheme theme, bool outgoing) {
  final look = theme.chatLook;
  final customBubble = look.color(
    outgoing ? ChatLookColor.outgoing : ChatLookColor.incoming,
  );
  return TextStyle(
    color:
        look.color(
          outgoing ? ChatLookColor.outgoingText : ChatLookColor.incomingText,
        ) ??
        (customBubble != null
            ? chatLookForeground(customBubble)
            : outgoing
            ? Colors.white
            : theme.textStrong),
    fontSize: look.size(ChatLookMetric.textSize),
    height: look.size(ChatLookMetric.textHeight),
    fontWeight: look.bold ? FontWeight.w700 : null,
    fontFamily: 'TideFont',
  );
}

Widget chatLookSurface(
  BuildContext context,
  ChatLookPart part, {
  required BoxDecoration decoration,
  required Widget child,
  double? width,
  double? height,
  EdgeInsetsGeometry? margin,
  EdgeInsetsGeometry? padding,
  BoxConstraints? constraints,
  Clip clipBehavior = Clip.none,
}) {
  final theme = TideTheme.of(context);
  final look = theme.chatLook;
  final style = look.style(part);
  final material = look.material(part);
  final radius = decoration.borderRadius ?? BorderRadius.zero;
  final fill = decoration.color ?? theme.surface;
  final glass =
      material == ChatLookMaterial.frost || material == ChatLookMaterial.liquid;
  var effective = decoration;
  if (style == ChatLookStyle.flat) {
    effective = effective.copyWith(
      border: Border.all(color: Colors.transparent),
      boxShadow: [],
    );
  } else if (style == ChatLookStyle.outline) {
    effective = effective.copyWith(
      border: Border.all(color: theme.border, width: 1.5),
      boxShadow: [],
    );
  } else if (style == ChatLookStyle.raised) {
    effective = effective.copyWith(
      boxShadow: const [
        BoxShadow(
          color: Color(0x33000000),
          offset: Offset(0, 4),
          blurRadius: 10,
        ),
      ],
    );
  }
  if (material == ChatLookMaterial.solid) {
    effective = effective.copyWith(color: fill.withValues(alpha: 1));
  } else if (glass) {
    effective = effective.copyWith(color: fill.withValues(alpha: .56));
  }
  Widget result = Container(
    width: width,
    height: height,
    constraints: constraints,
    padding: padding,
    clipBehavior: clipBehavior,
    decoration: effective,
    child: child,
  );
  // Keep effects behind the same clipped surface in both preview and chat.
  if (material == ChatLookMaterial.liquid) {
    final resolved = radius.resolve(Directionality.of(context));
    result = TideLiquidGlass.base(
      enabled: true,
      radius: resolved.topLeft.x,
      child: result,
    );
  } else if (glass) {
    result = ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: result,
      ),
    );
  }
  return margin == null ? result : Padding(padding: margin, child: result);
}

class SkyTideChatBubble extends StatelessWidget {
  const SkyTideChatBubble({
    super.key,
    required this.outgoing,
    required this.child,
  });
  final bool outgoing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final look = theme.chatLook;
    return chatLookSurface(
      context,
      ChatLookPart.bubble,
      padding: EdgeInsets.all(look.size(ChatLookMetric.bubblePadding)),
      decoration: BoxDecoration(
        color: chatLookBubbleColor(theme, outgoing),
        borderRadius: BorderRadius.circular(
          look.size(ChatLookMetric.bubbleRadius),
        ),
      ),
      child: child,
    );
  }
}

/// The chat header geometry is reused by the settings preview.
class SkyTideChatHeaderSurface extends StatelessWidget {
  const SkyTideChatHeaderSurface({
    super.key,
    required this.background,
    required this.child,
    this.safeArea = true,
  });

  final Color background;
  final Widget child;
  final bool safeArea;

  @override
  Widget build(BuildContext context) {
    final look = TideTheme.of(context).chatLook;
    if (!look.affects(ChatLookPart.header)) {
      final body = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: child,
      );
      return DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: .10),
              blurRadius: 7,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: safeArea ? SafeArea(bottom: false, child: body) : body,
      );
    }
    final inset = look.size(ChatLookMetric.headerInset);
    final surface = chatLookSurface(
      context,
      ChatLookPart.header,
      margin: EdgeInsets.symmetric(horizontal: inset),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(
          look.size(ChatLookMetric.headerRadius),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A000000),
            blurRadius: 7,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 8,
          vertical: look.size(ChatLookMetric.headerPadding),
        ),
        child: child,
      ),
    );
    return safeArea ? SafeArea(bottom: false, child: surface) : surface;
  }
}

class ChatLookCard extends StatelessWidget {
  const ChatLookCard({
    super.key,
    this.width,
    this.constraints,
    this.margin,
    this.padding,
    this.clipBehavior = Clip.none,
    required this.decoration,
    required this.child,
  });

  final double? width;
  final BoxConstraints? constraints;
  final EdgeInsetsGeometry? margin, padding;
  final Clip clipBehavior;
  final BoxDecoration decoration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final look = TideTheme.of(context).chatLook;
    if (!look.affects(ChatLookPart.card)) {
      return Container(
        width: width,
        constraints: constraints,
        margin: margin,
        padding: padding,
        clipBehavior: clipBehavior,
        decoration: decoration,
        child: child,
      );
    }
    final radius = look.metric(ChatLookMetric.cardRadius);
    final inset = look.metric(ChatLookMetric.cardPadding);
    final gap = look.metric(ChatLookMetric.cardGap);
    final scale = look.size(ChatLookMetric.cardWidth) / 100;
    final color = look.color(ChatLookColor.card);
    final body = chatLookSurface(
      context,
      ChatLookPart.card,
      width: width != null && width!.isFinite ? width! * scale : width,
      constraints: constraints?.copyWith(
        maxWidth: constraints!.maxWidth * scale,
      ),
      margin: gap == null ? margin : EdgeInsets.only(bottom: gap),
      padding: inset == null ? padding : EdgeInsets.all(inset),
      decoration: decoration.copyWith(
        color: color,
        borderRadius: radius == null ? null : BorderRadius.circular(radius),
      ),
      clipBehavior: clipBehavior,
      child: color == null
          ? child
          : ColorFilteredCardText(color: color, child: child),
    );
    if (width == double.infinity && scale < 1) {
      return FractionallySizedBox(widthFactor: scale, child: body);
    }
    if (width == null && constraints == null && scale < 1) {
      return LayoutBuilder(
        builder: (context, available) => available.hasBoundedWidth
            ? ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: available.maxWidth * scale,
                ),
                child: body,
              )
            : body,
      );
    }
    return body;
  }
}

/// Supplies a readable fallback for card content that uses inherited text.
class ColorFilteredCardText extends StatelessWidget {
  const ColorFilteredCardText({
    super.key,
    required this.color,
    required this.child,
  });
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final foreground = chatLookForeground(color);
    return DefaultTextStyle.merge(
      style: TextStyle(color: foreground),
      child: IconTheme.merge(
        data: IconThemeData(color: foreground),
        child: child,
      ),
    );
  }
}
