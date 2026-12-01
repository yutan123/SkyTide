import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Keeps the destination mounted behind a black curtain until the final reveal.
class DailyLaunchAnimation extends StatefulWidget {
  final Widget child;
  final bool force;
  final bool playEveryOpen;
  final String? lastPlayedDate;
  final Future<void> Function(String) savePlayedDate;
  final VoidCallback? _onDismissed;

  const DailyLaunchAnimation({
    super.key,
    required this.child,
    required this.lastPlayedDate,
    required this.savePlayedDate,
    this.force = false,
    this.playEveryOpen = false,
  }) : _onDismissed = null;

  const DailyLaunchAnimation._foreground({
    required this.lastPlayedDate,
    required this.savePlayedDate,
    required VoidCallback onDismissed,
  }) : child = const SizedBox.expand(),
       force = true,
       playEveryOpen = false,
       _onDismissed = onDismissed;

  static const background = Colors.black;
  static const duration = Duration(seconds: 3);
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
  late String? _recordedDate;
  bool _wasInBackground = false;
  OverlayEntry? _foregroundCurtain;

  String get _today {
    final now = DateTime.now();
    return '${now.year}-${now.month}-${now.day}';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _recordedDate = widget.lastPlayedDate;
    _visible = widget.playEveryOpen || widget.force || _recordedDate != _today;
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
    if (date != _recordedDate) unawaited(_saveDate(date));
    widget._onDismissed?.call();
  }

  Future<void> _saveDate(String date) async {
    try {
      await widget.savePlayedDate(date);
      _recordedDate = date;
    } catch (_) {
      // A failed date write should only cause the animation to play again.
    }
  }

  void _showForegroundCurtain() {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay != null) {
      // Returning to the app can land on a chat or settings route. Paint above
      // the navigator so the original home route doesn't cover/mute playback.
      final entry = OverlayEntry(
        builder: (_) => DailyLaunchAnimation._foreground(
          lastPlayedDate: _recordedDate,
          savePlayedDate: _saveDate,
          onDismissed: _removeForegroundCurtain,
        ),
      );
      _foregroundCurtain = entry;
      overlay.insert(entry);
      return;
    }
    _controller.reset();
    setState(() => _visible = true);
    _startAfterFrame();
  }

  void _removeForegroundCurtain() {
    final entry = _foregroundCurtain;
    _foregroundCurtain = null;
    if (entry == null) return;
    entry.remove();
    entry.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _wasInBackground = true;
      _removeForegroundCurtain();
      _dismiss();
    } else if (state == AppLifecycleState.resumed && _wasInBackground) {
      _wasInBackground = false;
      if (widget.playEveryOpen) _showForegroundCurtain();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _removeForegroundCurtain();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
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
                      key: const ValueKey('builtin-launch-stars'),
                      child: ColoredBox(
                        color: DailyLaunchAnimation.background,
                        child: CustomPaint(
                          painter: _ConstellationPainter(_controller, reduced),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                    builder: (context, scene) => Opacity(
                      key: const ValueKey('builtin-launch-curtain'),
                      opacity:
                          1 - _phase(_controller.value, reduced ? .35 : .90, 1),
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

typedef _Star = ({Offset point, double birth, double phase, double weight});
typedef _Link = ({int from, int to, double birth, bool cross});

class _ConstellationPainter extends CustomPainter {
  _ConstellationPainter(this.progress, this.reduced)
    : super(repaint: reduced ? null : progress);

  final Animation<double> progress;
  final bool reduced;

  static const _ice = Color(0xFFABDBFF);
  static const _violet = Color(0xFFADADFF);
  static const _white = Color(0xFFF1F8FF);
  static final _network = _makeNetwork();
  static final _brand = TextPainter(
    text: const TextSpan(
      text: 'SkyTide',
      style: TextStyle(
        color: _white,
        fontSize: 22,
        fontWeight: FontWeight.w600,
        letterSpacing: 5,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  static ({List<_Star> stars, List<_Link> links}) _makeNetwork() {
    const count = 58;
    final random = math.Random(77231);
    final stars = <_Star>[];
    final links = <_Link>[];
    for (var i = 0; i < count; i++) {
      final fraction = i / (count - 1);
      final birth = .015 + .75 * (1 - math.pow(1 - fraction, 2.5));
      final angle = i * 2.399963 + (random.nextDouble() - .5) * .68;
      final radius = i == 0
          ? 0.0
          : math.sqrt(fraction) * (.77 + random.nextDouble() * .23);
      final point = Offset(math.cos(angle), math.sin(angle)) * radius;
      if (i > 0) {
        final neighbors = List<int>.generate(i, (j) => j)
          ..sort(
            (a, b) => (stars[a].point - point).distanceSquared.compareTo(
              (stars[b].point - point).distanceSquared,
            ),
          );
        links.add((
          from: neighbors.first,
          to: i,
          birth: birth - .027,
          cross: false,
        ));
        if (i > 7 && (i % 3 != 0)) {
          final other = neighbors[1 + (i % 4 == 0 ? 1 : 0)];
          links.add((
            from: i.isEven ? i : other,
            to: i.isEven ? other : i,
            birth: birth + .012 + random.nextDouble() * .043,
            cross: true,
          ));
        }
      }
      stars.add((
        point: point,
        birth: birth,
        phase: random.nextDouble() * math.pi * 2,
        weight: .65 + random.nextDouble() * 1.05,
      ));
    }
    return (stars: stars, links: links);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = reduced ? .91 : progress.value;
    final compact = _phase(t, .69, .88);
    final brand = _phase(t, .73, .90);
    final center = size.center(Offset(0, -size.shortestSide * .065 * compact));
    final spread = size.shortestSide;
    final scale = ui.lerpDouble(1, .31, compact)!;
    final origin = size.center(Offset.zero);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(scale);
    final points = [
      for (final star in _network.stars)
        Offset(
          star.point.dx * spread * .47 +
              (reduced ? 0 : 3.0 * math.sin(star.phase + t * 7.2)),
          star.point.dy * math.min(size.height * .42, spread * .75) +
              (reduced ? 0 : 3.0 * math.cos(star.phase + t * 6.4)),
        ),
    ];
    final line = Paint()..strokeCap = StrokeCap.round;
    final dot = Paint();

    for (var i = 0; i < _network.links.length; i++) {
      final link = _network.links[i];
      if (t <= link.birth) continue;
      final age = ((t - link.birth) / (link.cross ? .095 : .128)).clamp(
        0.0,
        1.0,
      );
      final a = points[link.from];
      final b = points[link.to];
      final head = Offset.lerp(a, b, Curves.easeOutCubic.transform(age))!;
      final ink = link.cross ? _violet : _ice;
      line
        ..strokeWidth = (link.cross ? .85 : 1.15) + compact * .85
        ..color = ink.withValues(
          alpha:
              (link.cross ? .27 : .48) *
              (.72 + .28 * math.sin(i * 1.7 + t * 13)),
        );
      canvas.drawLine(a, head, line);
      if (reduced) continue;

      // The first pulse draws the edge; later pulses travel along it, even
      // while the entire network is contracting into its final mark.
      final travel = age < 1
          ? age
          : ((t - link.birth) * (2.0 + .23 * (i % 6)) + i * .133) % 1;
      if (age == 1 && travel > .48) continue;
      final fraction = age < 1
          ? Curves.easeOutCubic.transform(age)
          : travel / .48;
      final pulse = Offset.lerp(a, b, fraction)!;
      final trail = Offset.lerp(a, b, math.max(0, fraction - .29))!;
      final energy = age < 1 ? .9 : math.sin(fraction * math.pi) * .73;
      line
        ..strokeWidth = 1.55 + compact * 1.3
        ..color = ink.withValues(alpha: energy * .79);
      canvas.drawLine(trail, pulse, line);
      dot.color = _white.withValues(alpha: energy);
      canvas.drawCircle(pulse, 1.55 + compact * 1.1, dot);
    }

    for (var i = 0; i < points.length; i++) {
      final star = _network.stars[i];
      final fade = _phase(t, star.birth, star.birth + .12);
      if (fade == 0) continue;
      final twinkle = reduced
          ? .9
          : .78 + .22 * math.sin(star.phase + t * (12 + i % 8));
      final alpha = fade * twinkle;
      final r = (star.weight + compact * .95) * (.72 + twinkle * .40);
      dot.color = _ice.withValues(alpha: alpha * .13);
      canvas.drawCircle(points[i], r * 3.1, dot);
      dot.color = _ice.withValues(alpha: alpha * .32);
      canvas.drawCircle(points[i], r * 1.65, dot);
      dot.color = _white.withValues(alpha: alpha);
      canvas.drawCircle(points[i], r, dot);
    }
    canvas.restore();

    if (brand > 0) {
      final location = Offset(
        origin.dx - _brand.width / 2,
        origin.dy + spread * .23 + 10 * (1 - brand),
      );
      final bounds = location & _brand.size;
      canvas.saveLayer(
        bounds.inflate(2),
        Paint()..color = Colors.white.withValues(alpha: brand),
      );
      _brand.paint(canvas, location);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConstellationPainter old) =>
      old.progress != progress || old.reduced != reduced;
}
