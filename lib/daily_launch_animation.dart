import 'dart:async';
import 'dart:math' as math;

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
  // Keep the final stars visible while they are still lighting up.
  final fade = ((t - .94) / .06).clamp(0.0, 1.0);
  return 1 - fade * fade * fade;
}

typedef _Star = ({
  Offset point,
  double birth,
  double phase,
  double weight,
  int? parent,
});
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
  static const _shrinkStart = .50;
  static const _shrinkEnd = .66;
  static const _coreCount = 30;
  static const _outerStart = 54;
  static const _outerBirthStart = .70;
  static const _lastBirth = .994;
  static const _branchLead = .012;
  static const _branchGrowth = .050;

  static double _tailSpeed(double birth) =>
      ((birth - .52) / (_lastBirth - .52)).clamp(0.0, 1.0);

  // Evenly spaced star indices on an accelerating emission clock.
  static double _outerBirth(double index) =>
      _outerBirthStart +
      (_lastBirth - _outerBirthStart) * (1 - math.pow(1 - index, 1.58));

  static double _branchDuration(double birth) =>
      _branchGrowth - .038 * _tailSpeed(birth);

  static ({List<_Star> stars, List<_Link> links}) _makeNetwork() {
    const count = 108;
    final random = math.Random(77231);
    final stars = <_Star>[];
    final links = <_Link>[];
    for (var i = 0; i < count; i++) {
      // Keep the opening constellation, then grow in outward waves instead
      // of putting new stars inside the same shrinking footprint.
      final birth = switch (i) {
        < _coreCount => .015 + .48 * (1 - math.pow(1 - i / _coreCount, 1.35)),
        < _outerStart =>
          .52 + .18 * (i - _coreCount) / (_outerStart - _coreCount),
        _ => _outerBirth((i - _outerStart) / (count - _outerStart - 1)),
      };
      final angle = i * 2.399963 + (random.nextDouble() - .5) * .68;
      final radius = i == 0
          ? 0.0
          : i < _coreCount
          ? math.sqrt(i / (_coreCount - 1)) * (.77 + random.nextDouble() * .23)
          : (i < _outerStart
                    ? .70 + .35 * (i - _coreCount) / (_outerStart - _coreCount)
                    : 1.05 +
                          1.35 *
                              (i - _outerStart) /
                              (count - _outerStart - 1)) +
                (random.nextDouble() - .5) * .24;
      final point = Offset(math.cos(angle), math.sin(angle)) * radius;
      int? parent;
      if (i > 0) {
        final neighbors = List<int>.generate(i, (j) => j)
          ..sort(
            (a, b) => (stars[a].point - point).distanceSquared.compareTo(
              (stars[b].point - point).distanceSquared,
            ),
          );
        parent = neighbors.first;
        links.add((
          from: parent,
          to: i,
          birth: birth - (i < _coreCount ? .027 : _branchLead),
          cross: false,
        ));
        if (i > 7 && (i % 3 != 0)) {
          final other = neighbors[1 + (i % 4 == 0 ? 1 : 0)];
          links.add((
            from: i.isEven ? i : other,
            to: i.isEven ? other : i,
            birth:
                birth +
                .008 +
                random.nextDouble() * (i < _coreCount ? .045 : .020),
            cross: true,
          ));
        }
      }
      stars.add((
        point: point,
        birth: birth,
        phase: random.nextDouble() * math.pi * 2,
        weight: .65 + random.nextDouble() * 1.05,
        parent: i < _coreCount ? null : parent,
      ));
    }
    return (stars: stars, links: links);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final t = reduced ? 1.0 : progress.value;
    final compact = _phase(t, _shrinkStart, _shrinkEnd);
    final center = size.center(Offset.zero);
    final spread = size.shortestSide;
    final settle = _phase(t, _shrinkEnd, .74);
    final scale = 1 - .59 * compact + .04 * settle;
    final acceleration = math.max(0.0, t - .43);
    final surge = math.max(0.0, t - .55);
    // Continuous clock: no pulse jumps as the pullback gives way to the rush.
    final motion = t + 3.6 * acceleration * acceleration + 6 * surge * surge;

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(scale);
    final points = <Offset>[];
    final drift = reduced ? 0.0 : 3 - 2.5 * compact;
    final height = math.min(size.height * .42, spread * .75);
    for (final star in _network.stars) {
      final target = Offset(
        star.point.dx * spread * .47 +
            drift * math.sin(star.phase + motion * 7.2),
        star.point.dy * height + drift * math.cos(star.phase + motion * 6.4),
      );
      final parent = star.parent;
      final start = star.birth - _branchLead;
      points.add(
        parent == null || reduced
            ? target
            : Offset.lerp(
                points[parent],
                target,
                _phase(t, start, start + _branchDuration(star.birth)),
              )!,
      );
    }
    final line = Paint()..strokeCap = StrokeCap.round;
    final dot = Paint();

    for (var i = 0; i < _network.links.length; i++) {
      final link = _network.links[i];
      if (t <= link.birth) continue;
      final branch = !link.cross && _network.stars[link.to].parent != null;
      final late = link.birth >= _shrinkStart;
      final growTime = late
          ? (branch
                ? _branchDuration(_network.stars[link.to].birth)
                : .045 - .033 * _tailSpeed(link.birth))
          : (link.cross ? .095 : .128);
      final age = ((t - link.birth) / growTime).clamp(0.0, 1.0);
      final a = points[link.from];
      final b = points[link.to];
      final head = branch
          ? b
          : Offset.lerp(a, b, Curves.easeOutCubic.transform(age))!;
      final ink = link.cross ? _violet : _ice;
      line
        ..strokeWidth = (link.cross ? .85 : 1.15) + compact * 1.25
        ..color = ink.withValues(
          alpha:
              (late ? (link.cross ? .41 : .67) : (link.cross ? .27 : .48)) *
              (.72 + .28 * math.sin(i * 1.7 + motion * 13)),
        );
      canvas.drawLine(a, head, line);
      if (reduced) continue;

      // Let older pulses recede so the newly extending branches read clearly.
      if (age == 1 && compact > .9 && i % 4 != 0) continue;
      final travel = age < 1
          ? age
          : ((motion - link.birth) * (2.0 + .23 * (i % 6)) + i * .133) % 1;
      if (age == 1 && travel > .48) continue;
      final fraction = age < 1
          ? (branch ? 1.0 : Curves.easeOutCubic.transform(age))
          : travel / .48;
      final pulse = Offset.lerp(a, b, fraction)!;
      final trail = Offset.lerp(a, b, math.max(0, fraction - .29))!;
      final energy = age < 1 ? .9 : math.sin(fraction * math.pi) * .73;
      line
        ..strokeWidth = 1.55 + compact * 1.75
        ..color = ink.withValues(alpha: energy * .79);
      canvas.drawLine(trail, pulse, line);
      dot.color = _white.withValues(alpha: energy);
      canvas.drawCircle(pulse, 1.55 + compact * 1.45, dot);
    }

    for (var i = 0; i < points.length; i++) {
      final star = _network.stars[i];
      final fade = _phase(
        t,
        star.birth,
        star.birth +
            (star.birth < _shrinkStart
                ? .12
                : .042 - .036 * _tailSpeed(star.birth)),
      );
      if (fade == 0) continue;
      final twinkle = reduced
          ? .9
          : .78 + .22 * math.sin(star.phase + motion * (12 + i % 8));
      final alpha = fade * twinkle;
      final r = (star.weight + compact * 1.40) * (.72 + twinkle * .40);
      dot.color = _ice.withValues(alpha: alpha * .13);
      canvas.drawCircle(points[i], r * 3.1, dot);
      dot.color = _ice.withValues(alpha: alpha * .32);
      canvas.drawCircle(points[i], r * 1.65, dot);
      dot.color = _white.withValues(alpha: alpha);
      canvas.drawCircle(points[i], r, dot);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ConstellationPainter old) =>
      old.progress != progress || old.reduced != reduced;
}
