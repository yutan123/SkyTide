import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Keeps the destination mounted behind a black curtain until the final reveal.
class DailyLaunchAnimation extends StatefulWidget {
  final Widget child;
  final bool force;

  /// Ignores the daily limit on a fresh mount, not on foreground resumes.
  final bool playEveryLaunch;
  final String? lastPlayedDate;
  final Future<void> Function(String) savePlayedDate;

  const DailyLaunchAnimation({
    super.key,
    required this.child,
    required this.lastPlayedDate,
    required this.savePlayedDate,
    this.force = false,
    this.playEveryLaunch = false,
  });

  static const background = Colors.black;
  static const duration = Duration(milliseconds: 1440);
  static const systemUiStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    statusBarBrightness: Brightness.dark,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarIconBrightness: Brightness.light,
  );

  @override
  State<DailyLaunchAnimation> createState() => _DailyLaunchAnimationState();
}

class _DailyLaunchAnimationState extends State<DailyLaunchAnimation>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  late bool _visible;
  static final _noBlur = ui.ImageFilter.blur();

  String get _today {
    final now = DateTime.now();
    return '${now.year}-${now.month}-${now.day}';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _visible =
        widget.playEveryLaunch ||
        widget.force ||
        widget.lastPlayedDate != _today;
    _controller =
        AnimationController(
          vsync: this,
          duration: DailyLaunchAnimation.duration,
          animationBehavior: AnimationBehavior.preserve,
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed) _dismiss();
        });
    if (_visible) _startAfterFrame();
  }

  void _startAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_visible || _controller.isAnimating) return;
      _controller.duration = MediaQuery.disableAnimationsOf(context)
          ? const Duration(milliseconds: 220)
          : DailyLaunchAnimation.duration;
      _controller.forward(from: 0);
    });
  }

  void _dismiss() {
    if (!mounted || !_visible) return;
    _controller.stop();
    setState(() => _visible = false);
    final date = _today;
    if (date != widget.lastPlayedDate) unawaited(_saveDate(date));
  }

  Future<void> _saveDate(String date) async {
    try {
      await widget.savePlayedDate(date);
    } catch (_) {
      // A failed date write should only cause the animation to play again.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      // If the app leaves during its opening, don't cover the resumed page.
      _dismiss();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);

    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedBuilder(
          animation: _controller,
          child: widget.child,
          builder: (context, child) {
            final t = _controller.value;
            final blur = _visible && !reduced && t >= .38
                ? 12 * (1 - _phase(t, .50, .94))
                : 0.0;
            return ImageFiltered(
              enabled: blur > 0,
              imageFilter: blur > 0
                  ? ui.ImageFilter.blur(
                      sigmaX: blur,
                      sigmaY: blur,
                      tileMode: TileMode.clamp,
                    )
                  : _noBlur,
              child: child,
            );
          },
        ),
        if (_visible)
          BlockSemantics(
            child: Semantics(
              button: true,
              label: '跳过开屏动画',
              onTap: _dismiss,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: _dismiss,
                child: AnnotatedRegion<SystemUiOverlayStyle>(
                  value: DailyLaunchAnimation.systemUiStyle,
                  child: AnimatedBuilder(
                    animation: _controller,
                    child: RepaintBoundary(
                      key: const ValueKey('builtin-launch-slash'),
                      child: CustomPaint(
                        painter: _SlitOpeningPainter(_controller, reduced),
                        child: const SizedBox.expand(),
                      ),
                    ),
                    builder: (context, scene) => Opacity(
                      key: const ValueKey('builtin-launch-curtain'),
                      opacity: _curtainOpacity(_controller.value, reduced),
                      child: scene,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

double _phase(double t, double from, double to) =>
    Curves.easeInOutCubic.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

double _curtainOpacity(double t, bool reduced) {
  if (reduced) return 1 - _phase(t, .35, 1);
  // Fade out the last trace of the curtain.
  final fade = ((t - .94) / .06).clamp(0.0, 1.0);
  return 1 - fade * fade * fade;
}

class _SlitOpeningPainter extends CustomPainter {
  _SlitOpeningPainter(this.progress, this.reduced)
    : super(repaint: reduced ? null : progress);

  final Animation<double> progress;
  final bool reduced;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final bounds = Offset.zero & size;
    final black = Paint()..color = DailyLaunchAnimation.background;
    final t = progress.value;
    if (reduced) {
      canvas.drawRect(bounds, black);
      return;
    }

    const angle = -.52;
    final center = size.center(Offset.zero);
    final reach =
        (size.width * math.cos(angle) + size.height * math.sin(angle).abs()) /
            2 +
        24;
    final normalReach =
        (size.height * math.cos(angle) + size.width * math.sin(angle).abs()) /
        2;
    final opening = _phase(t, .38, .91);
    final halfGap = (normalReach + 24) * opening;
    canvas.save();
    canvas.clipRect(bounds);
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);
    final edge = normalReach + 32;
    if (halfGap == 0) {
      canvas.drawRect(Rect.fromLTRB(-reach, -edge, reach, edge), black);
    } else {
      canvas.drawRect(Rect.fromLTRB(-reach, -edge, reach, -halfGap), black);
      canvas.drawRect(Rect.fromLTRB(-reach, halfGap, reach, edge), black);
    }

    // One diagonal spine, with opposite glass faces widening away from its
    // pinched center. The faces travel together instead of drawing a stripe.
    final slide = _phase(t, .015, .44);
    final visibleReach = math.min(
      size.width / (2 * math.cos(angle)),
      size.height / (2 * math.sin(angle).abs()),
    );
    final travel = (reach + visibleReach + 18) * (slide - 1);
    final strength = _phase(t, .035, .14) * (1 - _phase(t, .46, .82));
    if (strength > 0) {
      final wing = reach * (.29 + .18 * _phase(t, .22, .50));
      final gap = halfGap * .96;
      for (final direction in [-1.0, 1.0]) {
        canvas.save();
        canvas.translate(travel, direction * gap);
        canvas.scale(direction, direction);
        _drawFace(
          canvas,
          length: reach,
          width: wing,
          strength: strength,
          cool: direction > 0,
          opening: opening,
        );
        canvas.restore();
      }
    }
    canvas.restore();
  }

  static void _drawFace(
    Canvas canvas, {
    required double length,
    required double width,
    required double strength,
    required bool cool,
    required double opening,
  }) {
    final tint = cool ? const Color(0xFFA3BAFF) : const Color(0xFF99D6FF);
    final bright = cool ? const Color(0xFFD7E6FF) : const Color(0xFFFFF1D8);
    final tip = Offset(length, 0);
    final face = Path()
      ..lineTo(tip.dx, tip.dy)
      ..lineTo(length * .96, width * .82)
      ..quadraticBezierTo(length * .93, width, length * .85, width * .91)
      ..cubicTo(length * .55, width * .62, length * .20, width * .27, 0, 0)
      ..close();
    final bounds = Rect.fromLTWH(0, 0, length, width);
    canvas.drawPath(
      face,
      Paint()
        ..shader = LinearGradient(
          colors: [
            tint.withValues(alpha: .06 * strength),
            Color.lerp(bright, tint, .55)!.withValues(alpha: .60 * strength),
            tint.withValues(alpha: .34 * strength),
            tint.withValues(alpha: 0),
          ],
          stops: const [0, .47, .86, 1],
        ).createShader(bounds),
    );
    // A narrower facet catches the light along the diagonal edge.
    final facet = Path()
      ..lineTo(tip.dx, tip.dy)
      ..quadraticBezierTo(length * .46, width * .30, 0, 0)
      ..close();
    canvas.drawPath(
      facet,
      Paint()
        ..shader = LinearGradient(
          colors: [
            bright.withValues(alpha: .38 * strength),
            bright.withValues(alpha: .61 * strength),
            tint.withValues(alpha: 0),
          ],
          stops: const [0, .34, 1],
        ).createShader(bounds),
    );
    canvas.drawLine(
      Offset.zero,
      tip,
      Paint()
        ..strokeWidth = 1.5 + 1.5 * (1 - opening)
        ..shader = LinearGradient(
          colors: [
            Colors.white.withValues(alpha: .87 * strength),
            bright.withValues(alpha: .78 * strength),
            tint.withValues(alpha: 0),
          ],
          stops: const [0, .50, 1],
        ).createShader(bounds),
    );
  }

  @override
  bool shouldRepaint(covariant _SlitOpeningPainter old) =>
      old.progress != progress || old.reduced != reduced;
}
