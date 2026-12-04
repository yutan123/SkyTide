import 'photo_image_provider.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'chat_look.dart';
import 'chat_look_widgets.dart';
import 'theme.dart';

class ChatImageFrame extends StatelessWidget {
  const ChatImageFrame({
    super.key,
    required this.image,
    this.ratio = 1,
    this.errorBuilder,
  });
  final ImageProvider image;
  final double ratio;
  final ImageErrorWidgetBuilder? errorBuilder;

  @override
  Widget build(BuildContext context) {
    final theme = TideTheme.of(context);
    final look = theme.chatLook;
    final framingRatio = look.style(ChatLookPart.image) == ChatLookStyle.crop
        ? 1.0
        : ratio;
    final width = framingRatio >= 1
        ? math.min(240.0, 144 * framingRatio)
        : 144.0;
    final height = framingRatio >= 1
        ? 144.0
        : math.min(260.0, 144 / framingRatio);
    final border = look.color(ChatLookColor.image);
    final fit = chatLookMediaFit(look, ChatLookPart.image, BoxFit.cover);
    final picture = Image(image: image, fit: fit, errorBuilder: errorBuilder);
    final radius = BorderRadius.circular(look.size(ChatLookMetric.imageRadius));
    final framed =
        border != null ||
        look.style(ChatLookPart.image) == ChatLookStyle.outline;
    return LayoutBuilder(
      builder: (context, constraints) {
        final frameWidth = chatLookMediaWidth(
          look,
          ChatLookMetric.imageScale,
          width,
          constraints.maxWidth,
        );
        final frameHeight = height * frameWidth / width;
        if (!look.affects(ChatLookPart.image)) {
          return ClipRRect(
            borderRadius: radius,
            child: SizedBox(
              width: frameWidth,
              height: frameHeight,
              child: picture,
            ),
          );
        }
        return chatLookSurface(
          context,
          ChatLookPart.image,
          width: frameWidth,
          height: frameHeight,
          padding: framed ? const EdgeInsets.all(2) : null,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: radius,
            color: framed || fit == BoxFit.contain ? theme.surface : null,
            border: border == null ? null : Border.all(color: border, width: 2),
          ),
          child: picture,
        );
      },
    );
  }
}

/// Keeps square photos at 144 × 144 and bounds unusually long screenshots.
class ChatImage extends StatefulWidget {
  const ChatImage({super.key, required this.path});

  final String path;

  @override
  State<ChatImage> createState() => _ChatImageState();
}

class _ChatImageState extends State<ChatImage> {
  ImageStream? _stream;
  late final ImageStreamListener _listener;
  double _ratio = 1;

  @override
  void initState() {
    super.initState();
    _listener = ImageStreamListener((info, synchronousCall) {
      final ratio = info.image.width / info.image.height;
      info.dispose();
      if (mounted && ratio != _ratio) {
        setState(() => _ratio = ratio);
      }
    }, onError: (Object error, StackTrace? stack) {});
  }

  ImageProvider get _provider =>
      ResizeImage.resizeIfNeeded(720, null, photoImageProvider(widget.path));

  void _resolve() {
    _stream?.removeListener(_listener);
    _stream = _provider.resolve(createLocalImageConfiguration(context));
    _stream!.addListener(_listener);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(ChatImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _ratio = 1;
      _resolve();
    }
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChatImageFrame(
      image: _provider,
      ratio: _ratio,
      errorBuilder: (_, __, ___) =>
          const Center(child: Icon(Icons.broken_image_outlined)),
    );
  }
}
