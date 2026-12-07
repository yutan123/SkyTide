import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'chat_look.dart';
import 'theme.dart';
import 'tide_liquid_glass.dart';
import 'tide_satin_glass.dart';
import 'wallpaper_readability.dart';
import 'ui_components.dart' show SkyTideAvatar;

double chatLookMessageWidth(
  ChatLook look,
  double width, {
  double reserved = 0,
  double avatarSideWidth = 0,
}) => math.max(
  0.0,
  math.min(
    width * look.size(ChatLookMetric.bubbleWidth) / 100 + avatarSideWidth,
    width - 2 * look.size(ChatLookMetric.sideInset) - reserved,
  ),
);

double chatLookAvatarSideWidth(ChatLook look) => look.avatarPosition.isBeside
    ? look.size(ChatLookMetric.avatarSize) + look.size(ChatLookMetric.avatarGap)
    : 0;

class SkyTideChatMessageAvatar extends StatelessWidget {
  const SkyTideChatMessageAvatar({
    super.key,
    required this.name,
    required this.outgoing,
    required this.child,
    this.path,
    this.image,
  });

  final String name;
  final bool outgoing;
  final String? path;
  final ImageProvider? image;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final look = TideTheme.of(context).chatLook;
    final size = look.size(ChatLookMetric.avatarSize);
    final gap = look.size(ChatLookMetric.avatarGap);
    final avatar = SkyTideAvatar(
      name: name,
      size: size,
      radius: size * look.size(ChatLookMetric.avatarRoundness) / 200,
      path: path,
      image: image,
    );
    if (look.avatarPosition == ChatAvatarPosition.above) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: outgoing
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        textDirection: TextDirection.ltr,
        children: [
          avatar,
          SizedBox(height: gap),
          child,
        ],
      );
    }
    final message = Flexible(child: child);
    return Row(
      mainAxisSize: MainAxisSize.min,
      textDirection: TextDirection.ltr,
      crossAxisAlignment: switch (look.avatarPosition) {
        ChatAvatarPosition.besideCenter => CrossAxisAlignment.center,
        ChatAvatarPosition.besideBottom => CrossAxisAlignment.end,
        _ => CrossAxisAlignment.start,
      },
      children: outgoing
          ? [message, SizedBox(width: gap), avatar]
          : [avatar, SizedBox(width: gap), message],
    );
  }
}

const chatLookLegacyTextHeight = TextHeightBehavior(
  applyHeightToFirstAscent: false,
  applyHeightToLastDescent: false,
);

BoxFit chatLookMediaFit(ChatLook look, ChatLookPart part, BoxFit fallback) =>
    switch (look.style(part)) {
      ChatLookStyle.crop => BoxFit.cover,
      ChatLookStyle.fit => BoxFit.contain,
      _ => fallback,
    };

/// Leave room for the upper end of the size slider on narrow screens.
double chatLookMediaWidth(
  ChatLook look,
  ChatLookMetric field,
  double base,
  double maxWidth,
) {
  final custom = look.metric(field);
  if (custom == null) return math.min(base, maxWidth);
  return math.min(base, maxWidth * 100 / field.max) * custom / 100;
}

// Keep the saved material even if the global glass switch is disabled.
ChatLookMaterial effectiveChatMaterial(TideTheme theme, ChatLookPart part) {
  final material = theme.chatLook.material(part);
  if (part == ChatLookPart.card &&
      material == ChatLookMaterial.inherit &&
      theme.useLiquidGlass) {
    return ChatLookMaterial.liquid;
  }
  return material == ChatLookMaterial.liquid && !theme.enableLiquidGlass
      ? ChatLookMaterial.solid
      : material;
}

double _glassTintAlpha(ChatLookMaterial material) => switch (material) {
  ChatLookMaterial.liquid => TideLiquidGlass.chatTintAlpha,
  ChatLookMaterial.frost => .46,
  _ => 1,
};

Color _visibleFill(TideTheme theme, ChatLookPart part, Color fill) {
  final material = effectiveChatMaterial(theme, part);
  if (material == ChatLookMaterial.satin) {
    return Color.alphaBlend(
      TideSatinGlassBackdrop.softTint(
        theme.isDark,
        fill,
      ).withValues(alpha: TideSatinGlassBackdrop.tintStrength(theme.isDark)),
      theme.pageBackground,
    );
  }
  return Color.alphaBlend(
    fill.withValues(alpha: _glassTintAlpha(material)),
    theme.pageBackground,
  );
}

Color chatLookForeground(Color background) =>
    wallpaperContrast(Colors.white, background) >=
        wallpaperContrast(const Color(0xFF24212A), background)
    ? Colors.white
    : wallpaperForeground(const Color(0xFF24212A), background);

bool chatLookLightHeader(TideTheme theme, Color background) =>
    chatLookHeaderForeground(theme, background).computeLuminance() < .18;

Color chatLookHeaderForeground(TideTheme theme, Color background) =>
    (theme.chatLook.color(ChatLookColor.header) == null
        ? theme.appearanceColor('textStrong')
        : null) ??
    _readableHeaderForeground(
      _visibleFill(theme, ChatLookPart.header, background),
    );

Color _readableHeaderForeground(Color fill) {
  final preferred = chatLookForeground(fill) == Colors.white
      ? const Color(0xFFF5F2F7)
      : const Color(0xFF24212A);
  return wallpaperForeground(preferred, fill);
}

Color chatLookCardText(TideTheme theme, Color fallback, {bool muted = false}) {
  final color = theme.chatLook.color(ChatLookColor.card);
  if (color == null) return fallback;
  final foreground = chatLookForeground(
    _visibleFill(theme, ChatLookPart.card, color),
  );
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
        (customBubble != null ||
                effectiveChatMaterial(theme, ChatLookPart.bubble) ==
                    ChatLookMaterial.satin ||
                _glassTintAlpha(
                      effectiveChatMaterial(theme, ChatLookPart.bubble),
                    ) <
                    1
            ? chatLookForeground(
                _visibleFill(
                  theme,
                  ChatLookPart.bubble,
                  chatLookBubbleColor(theme, outgoing),
                ),
              )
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
  Color? foreground,
}) {
  final theme = TideTheme.of(context);
  final look = theme.chatLook;
  final style = look.style(part);
  final material = effectiveChatMaterial(theme, part);
  final radius = decoration.borderRadius ?? BorderRadius.zero;
  final fill = decoration.color ?? theme.surface;
  final liquid = material == ChatLookMaterial.liquid;
  final frost = material == ChatLookMaterial.frost;
  final satin = material == ChatLookMaterial.satin;
  final tint = frost
      ? theme.readableWallpaperTint(
          foreground ??
              switch (part) {
                ChatLookPart.header => chatLookHeaderForeground(theme, fill),
                ChatLookPart.card => chatLookCardText(theme, theme.textStrong),
                ChatLookPart.bubble => chatLookForeground(
                  _visibleFill(theme, part, fill),
                ),
                ChatLookPart.thought ||
                ChatLookPart.voice ||
                ChatLookPart.file ||
                ChatLookPart.composer => chatExtraForeground(
                  theme,
                  part,
                  fill,
                  theme.textStrong,
                ),
                _ => theme.textStrong,
              },
          fill: fill.withValues(alpha: _glassTintAlpha(material)),
          localWallpaper: LocalWallpaperReadability.of(context),
        )
      : Colors.transparent;
  var effective = decoration;
  if (style == ChatLookStyle.flat) {
    effective = effective.copyWith(
      border: Border.all(color: Colors.transparent),
      boxShadow: [],
    );
  } else if (style == ChatLookStyle.outline) {
    effective = effective.copyWith(
      border: part == ChatLookPart.image && decoration.border != null
          ? decoration.border
          : Border.all(
              color: Color.alphaBlend(
                theme.primary.withValues(alpha: .55),
                theme.border,
              ),
              width: 1.5,
            ),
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
  } else if (frost) {
    effective = effective.copyWith(
      color: Color.alphaBlend(
        tint,
        fill.withValues(alpha: _glassTintAlpha(material)),
      ),
    );
  } else if (liquid || satin) {
    // The backdrop provides its own tint; don't paint over it.
    effective = effective.copyWith(color: Colors.transparent);
  }
  final shadow = (liquid || frost || satin) ? effective.boxShadow : null;
  if (shadow != null) effective = effective.copyWith(boxShadow: const []);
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
  if (liquid) {
    final resolved = radius.resolve(Directionality.of(context));
    result = TideLiquidGlass.chat(
      tint: fill,
      tuning: look.material(part) == ChatLookMaterial.liquid
          ? look.glassTuning(part)
          : null,
      radius: resolved.topLeft.x,
      child: result,
    );
  } else if (satin) {
    result = Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: TideSatinGlassBackdrop(
            radius: radius.resolve(Directionality.of(context)),
            tint: fill,
            dark: theme.isDark,
            softenTint: true,
            showRim: effective.border == null && style != ChatLookStyle.flat,
          ),
        ),
        result,
      ],
    );
  } else if (frost) {
    result = ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: result,
      ),
    );
  }
  if (shadow != null && shadow.isNotEmpty) {
    result = liquid || satin
        ? CustomPaint(
            painter: _ExteriorGlassShadow(
              radius.resolve(Directionality.of(context)),
              shadow,
            ),
            child: result,
          )
        : DecoratedBox(
            decoration: BoxDecoration(borderRadius: radius, boxShadow: shadow),
            child: result,
          );
  }
  return margin == null ? result : Padding(padding: margin, child: result);
}

// A normal BoxShadow paints underneath the lens too, obscuring the backdrop.
class _ExteriorGlassShadow extends CustomPainter {
  const _ExteriorGlassShadow(this.radius, this.shadows);
  final BorderRadius radius;
  final List<BoxShadow> shadows;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = radius.toRRect(rect);
    canvas.save();
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(rect.inflate(100))
        ..addRRect(shape),
    );
    for (final shadow in shadows) {
      canvas.drawRRect(
        shape.shift(shadow.offset).inflate(shadow.spreadRadius),
        shadow.toPaint(),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ExteriorGlassShadow oldDelegate) =>
      radius != oldDelegate.radius || shadows != oldDelegate.shadows;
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
      foreground: chatLookMessageStyle(theme, outgoing).color,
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
    final inset = look.size(
      ChatLookMetric.headerInset,
      look.material(ChatLookPart.header).hasFloatingHeaderDefaults ? 8 : 0,
    );
    final surface = chatLookSurface(
      context,
      ChatLookPart.header,
      margin: EdgeInsets.symmetric(horizontal: inset),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(
          look.size(
            ChatLookMetric.headerRadius,
            look.material(ChatLookPart.header).hasFloatingHeaderDefaults
                ? 22
                : 0,
          ),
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
    this.managesContentPadding = false,
    this.clipBehavior = Clip.none,
    required this.decoration,
    required this.child,
  });

  final double? width;
  final BoxConstraints? constraints;
  final EdgeInsetsGeometry? margin, padding;
  final bool managesContentPadding;
  final Clip clipBehavior;
  final BoxDecoration decoration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final look = theme.chatLook;
    if (!look.affects(ChatLookPart.card) && !theme.useLiquidGlass) {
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
    Widget surface({double? surfaceWidth, BoxConstraints? limits}) =>
        chatLookSurface(
          context,
          ChatLookPart.card,
          width: surfaceWidth,
          constraints: limits,
          margin: gap == null
              ? margin
              : (margin ?? EdgeInsets.zero)
                    .resolve(Directionality.of(context))
                    .copyWith(bottom: gap),
          padding: inset == null || managesContentPadding
              ? padding
              : EdgeInsets.all(inset),
          decoration: decoration.copyWith(
            color: color,
            borderRadius: radius == null ? null : BorderRadius.circular(radius),
          ),
          clipBehavior: clipBehavior,
          child: color == null
              ? child
              : ColorFilteredCardText(
                  color: _visibleFill(
                    TideTheme.of(context),
                    ChatLookPart.card,
                    color,
                  ),
                  child: child,
                ),
        );
    if (scale == 1) return surface(surfaceWidth: width, limits: constraints);
    return LayoutBuilder(
      builder: (context, available) {
        // First find the width the parent actually allows. Scaling an
        // independent screen-width cap does nothing when the chat is narrower.
        final maxWidth = math.min(
          available.maxWidth,
          math.min(
            width ?? double.infinity,
            constraints?.maxWidth ?? double.infinity,
          ),
        );
        if (!maxWidth.isFinite)
          return surface(surfaceWidth: width, limits: constraints);
        final target = maxWidth * scale;
        return Align(
          alignment: AlignmentDirectional.topStart,
          widthFactor: 1,
          heightFactor: 1,
          child: surface(
            surfaceWidth: width == null ? null : target,
            limits: BoxConstraints(
              minWidth: math.min(constraints?.minWidth ?? 0, target),
              maxWidth: target,
              minHeight: constraints?.minHeight ?? 0,
              maxHeight: constraints?.maxHeight ?? double.infinity,
            ),
          ),
        );
      },
    );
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

/// Shared extra chat surfaces for the live room and appearance preview.
Color chatExtraColor(TideTheme theme, ChatLookPart part, Color fallback) =>
    theme.chatLook.color(ChatLookColor.values.byName(part.name)) ?? fallback;

Color chatExtraForeground(
  TideTheme theme,
  ChatLookPart part,
  Color fill,
  Color fallback,
) =>
    theme.chatLook.color(ChatLookColor.values.byName('${part.name}Text')) ??
    (theme.chatLook.color(ChatLookColor.values.byName(part.name)) != null ||
            effectiveChatMaterial(theme, part) == ChatLookMaterial.satin ||
            _glassTintAlpha(effectiveChatMaterial(theme, part)) < 1
        ? chatLookForeground(_visibleFill(theme, part, fill))
        : fallback);

double chatExtraTextSize(TideTheme theme, ChatLookPart part, double fallback) =>
    theme.chatLook.size(
      ChatLookMetric.values.byName('${part.name}TextSize'),
      fallback,
    );

class ChatExtraSurface extends StatelessWidget {
  const ChatExtraSurface({
    super.key,
    required this.part,
    required this.decoration,
    required this.child,
    this.padding,
    this.margin,
    this.constraints,
  });
  final ChatLookPart part;
  final BoxDecoration decoration;
  final Widget child;
  final EdgeInsetsGeometry? padding, margin;
  final BoxConstraints? constraints;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final look = theme.chatLook;
    if (!look.affects(part)) {
      return Container(
        decoration: decoration,
        padding: padding,
        margin: margin,
        constraints: constraints,
        child: child,
      );
    }
    final radius = look.metric(
      ChatLookMetric.values.byName('${part.name}Radius'),
    );
    final inset = look.metric(
      ChatLookMetric.values.byName('${part.name}Padding'),
    );
    return chatLookSurface(
      context,
      part,
      constraints: constraints,
      margin: margin,
      padding: inset == null ? padding : EdgeInsets.all(inset),
      decoration: decoration.copyWith(
        color: chatExtraColor(theme, part, decoration.color ?? theme.surface),
        borderRadius: radius == null ? null : BorderRadius.circular(radius),
      ),
      child: child,
    );
  }
}
