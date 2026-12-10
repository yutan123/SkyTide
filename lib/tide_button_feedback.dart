import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'glass_motion_repaint.dart';
import 'tide_haptics.dart';

/// Larger surfaces travel farther for the same scale change.
abstract final class TidePressScale {
  static const card = .018;
  static const row = .025;
  static const compact = .075;
}

/// A return-to-anchor animation is visual only, not another activation.
class TideButtonRecoil extends ChangeNotifier {
  bool _returnPlayed = false;
  bool _disposed = false;
  int _returnGeneration = 0;

  void play() => notifyListeners();

  /// Start as the compact control becomes visible, not after the animation
  /// has fully stopped. Defer a frame so newly built targets can subscribe.
  void trackReturn(double progress, {required bool returning}) {
    if (!returning) {
      if (_returnPlayed) _returnGeneration++;
      _returnPlayed = false;
      return;
    }
    if (progress < .72 || _returnPlayed) return;
    _returnPlayed = true;
    final generation = ++_returnGeneration;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && generation == _returnGeneration) play();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

final tideButtonOverlay = WidgetStateProperty.resolveWith<Color?>((states) {
  if (states.contains(WidgetState.pressed)) return Colors.transparent;
  return null; // Let selection controls keep their native keyboard focus style.
});

ButtonStyle tideJellyButtonStyle(Color accent, {double scaleAmount = .05}) =>
    ButtonStyle(
      splashFactory: NoSplash.splashFactory,
      overlayColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.pressed)) return Colors.transparent;
        if (states.contains(WidgetState.focused)) {
          return accent.withValues(alpha: .16);
        }
        if (states.contains(WidgetState.hovered)) {
          return accent.withValues(alpha: .07);
        }
        return null;
      }),
      backgroundBuilder: (_, states, child) => TidePressTarget(
        enabled: !states.contains(WidgetState.disabled),
        materialPressed: states.contains(WidgetState.pressed),
        scaleAmount: scaleAmount,
        child: child!,
      ),
    );

extension TideButtonTheme on ThemeData {
  ThemeData withTideButtons() {
    final style = tideJellyButtonStyle(colorScheme.primary);
    return copyWith(
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      textButtonTheme: TextButtonThemeData(style: style),
      filledButtonTheme: FilledButtonThemeData(style: style),
      elevatedButtonTheme: ElevatedButtonThemeData(style: style),
      outlinedButtonTheme: OutlinedButtonThemeData(style: style),
      iconButtonTheme: IconButtonThemeData(
        style: tideJellyButtonStyle(
          colorScheme.primary,
          scaleAmount: TidePressScale.compact,
        ),
      ),
      checkboxTheme: checkboxTheme.copyWith(overlayColor: tideButtonOverlay),
      radioTheme: radioTheme.copyWith(overlayColor: tideButtonOverlay),
      switchTheme: switchTheme.copyWith(overlayColor: tideButtonOverlay),
    );
  }
}

/// Paint-only feedback for controls that already own their tap/drag semantics.
/// A passive listener never wins the gesture arena or runs the action itself.
class TidePressTarget extends StatefulWidget {
  const TidePressTarget({
    super.key,
    required this.child,
    this.enabled = true,
    this.materialPressed = false,
    this.repaintGlass = false,
    this.scaleAmount = .05,
    this.recoil,
  });

  final Widget child;
  final bool enabled;
  final bool materialPressed;
  final bool repaintGlass;
  final double scaleAmount;
  final TideButtonRecoil? recoil;

  @override
  State<TidePressTarget> createState() => _TidePressTargetState();
}

class _TidePressTargetState extends State<TidePressTarget> {
  // Flutter dispatches the same down event from the deepest hit to its
  // ancestors. Claim the original event, not its per-target transformed copy.
  static final _claimed = Expando<bool>();
  final _motion = GlobalKey<_TideJellyState>();
  int? _pointer;
  Offset? _origin;

  @override
  void didUpdateWidget(covariant TidePressTarget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && oldWidget.enabled) {
      // An action can disable itself while its release spring is playing.
      // Only cancel an actual held press, not a completed tap's feedback.
      if (_pointer case final pointer?) {
        _end(pointer, pulse: false);
      } else if (oldWidget.materialPressed) {
        _motion.currentState?.press(false);
      }
    } else if (widget.enabled &&
        _pointer == null &&
        widget.materialPressed != oldWidget.materialPressed) {
      _motion.currentState?.press(widget.materialPressed);
    }
  }

  void _end(int pointer, {required bool pulse}) {
    if (pointer != _pointer) return;
    _pointer = null;
    _origin = null;
    final motion = _motion.currentState;
    motion?.press(false);
    if (pulse) motion?.quickTap();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: widget.enabled
        ? (event) {
            if (event.buttons != kPrimaryButton) return;
            final original = event.original ?? event;
            if (_claimed[original] == true) return;
            _claimed[original] = true;
            if (_pointer != null) return;
            _pointer = event.pointer;
            _origin = event.position;
            _motion.currentState?.press(true);
          }
        : null,
    onPointerMove: (event) {
      final origin = _origin;
      if (origin != null && (event.position - origin).distance > kTouchSlop) {
        _end(event.pointer, pulse: false);
      }
    },
    onPointerUp: (event) => _end(event.pointer, pulse: true),
    onPointerCancel: (event) => _end(event.pointer, pulse: false),
    child: _TideJelly(
      key: _motion,
      repaintGlass: widget.repaintGlass,
      scaleAmount: widget.scaleAmount,
      recoil: widget.recoil,
      child: widget.child,
    ),
  );
}

extension TideListTileFeedback on ListTile {
  Widget get withTidePress => enabled && (onTap != null || onLongPress != null)
      ? TidePressTarget(scaleAmount: TidePressScale.row, child: this)
      : this;
}

/// For custom painted actions that already use a GestureDetector. Drag and
/// long-press surfaces with their own animation should keep that gesture.
class TideTapGesture extends GestureDetector {
  TideTapGesture({
    super.key,
    super.child,
    super.onTap,
    super.onLongPress,
    super.onLongPressStart,
    super.onLongPressMoveUpdate,
    super.onLongPressEnd,
    super.onLongPressCancel,
    super.behavior,
    this.scaleAmount = .05,
  });

  final double scaleAmount;

  @override
  Widget build(BuildContext context) {
    final gesture = super.build(context);
    return onTap == null && onLongPress == null && onLongPressStart == null
        ? gesture
        : TidePressTarget(
            scaleAmount: scaleAmount,
            repaintGlass: true,
            child: gesture,
          );
  }
}

/// Standard focus, semantics and gesture cancellation with no pressed ink.
class TideInkButton extends StatefulWidget {
  const TideInkButton({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius,
    this.customBorder,
    this.haptic = false,
    this.scaleAmount = .05,
    this.repaintGlass = false,
    this.recoil,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius? borderRadius;
  final ShapeBorder? customBorder;
  final bool haptic;
  final double scaleAmount;
  final bool repaintGlass;
  final TideButtonRecoil? recoil;

  @override
  State<TideInkButton> createState() => _TideInkButtonState();
}

class _TideInkButtonState extends State<TideInkButton> {
  final _target = GlobalKey<_TidePressTargetState>();

  @override
  Widget build(BuildContext context) {
    final action = widget.onTap;
    return TidePressTarget(
      key: _target,
      enabled: action != null || widget.onLongPress != null,
      recoil: widget.recoil,
      scaleAmount: widget.scaleAmount,
      repaintGlass: widget.repaintGlass,
      child: InkWell(
        borderRadius: widget.borderRadius,
        customBorder: widget.customBorder,
        onTap: action == null
            ? null
            : () {
                // Also handles keyboard and accessibility activation.
                _target.currentState?._motion.currentState?.quickTap();
                if (widget.haptic) TideHaptics.tap();
                action();
              },
        onLongPress: widget.onLongPress,
        enableFeedback: !widget.haptic,
        highlightColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
        child: widget.child,
      ),
    );
  }
}

/// Used around a trigger that owns an anchored menu; no extra gesture layer.
class TideRecoilSurface extends StatelessWidget {
  const TideRecoilSurface({
    super.key,
    required this.recoil,
    required this.child,
  });
  final TideButtonRecoil recoil;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _TideJelly(recoil: recoil, repaintGlass: true, child: child);
}

class _TideJelly extends StatefulWidget {
  const _TideJelly({
    super.key,
    required this.child,
    this.scaleAmount = .05,
    this.repaintGlass = false,
    this.recoil,
  });

  final Widget child;
  final double scaleAmount;
  final bool repaintGlass;
  final TideButtonRecoil? recoil;

  @override
  State<_TideJelly> createState() => _TideJellyState();
}

class _TideJellyState extends State<_TideJelly>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, value: 1);
  Animatable<double> _scale = ConstantTween(1.0);
  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    widget.recoil?.addListener(_recoil);
  }

  @override
  void didUpdateWidget(covariant _TideJelly oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.recoil != oldWidget.recoil) {
      oldWidget.recoil?.removeListener(_recoil);
      widget.recoil?.addListener(_recoil);
    }
  }

  void _play(Animatable<double> scale, int milliseconds) {
    if (_reduceMotion) return;
    _scale = scale;
    _clock.duration = Duration(milliseconds: milliseconds);
    _clock.forward(from: 0);
  }

  void _spring(double from) {
    final gentle = widget.scaleAmount <= TidePressScale.row;
    _play(
      Tween<double>(begin: from, end: 1).chain(
        CurveTween(curve: gentle ? Curves.easeOutBack : Curves.elasticOut),
      ),
      gentle ? 220 : 360,
    );
  }

  void press(bool pressed) {
    _pressed = pressed;
    final from = _scale.evaluate(_clock);
    if (pressed) {
      _play(
        Tween<double>(
          begin: from,
          end: 1 - widget.scaleAmount,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        85,
      );
    } else {
      _spring(from);
    }
  }

  void quickTap() {
    // A quick pointer tap can finish before the first pressed frame.
    if (_scale.evaluate(_clock) > 1 - widget.scaleAmount * .3) {
      _spring(1 - widget.scaleAmount);
    }
  }

  void _recoil() {
    if (_pressed) return;
    _play(
      TweenSequence<double>([
        TweenSequenceItem(
          tween: Tween(
            begin: _scale.evaluate(_clock),
            end: .94,
          ).chain(CurveTween(curve: Curves.easeOut)),
          weight: 12,
        ),
        TweenSequenceItem(
          tween: Tween(
            begin: .94,
            end: 1.065,
          ).chain(CurveTween(curve: Curves.easeInOut)),
          weight: 26,
        ),
        TweenSequenceItem(
          tween: Tween(
            begin: 1.065,
            end: .975,
          ).chain(CurveTween(curve: Curves.easeInOut)),
          weight: 22,
        ),
        TweenSequenceItem(
          tween: Tween(
            begin: .975,
            end: 1.028,
          ).chain(CurveTween(curve: Curves.easeInOut)),
          weight: 19,
        ),
        TweenSequenceItem(
          tween: Tween(
            begin: 1.028,
            end: 1.0,
          ).chain(CurveTween(curve: Curves.easeOut)),
          weight: 21,
        ),
      ]),
      235,
    );
  }

  @override
  void dispose() {
    widget.recoil?.removeListener(_recoil);
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _clock,
    child: widget.repaintGlass
        ? GlassMotionRepaint(motion: _clock, child: widget.child)
        : widget.child,
    builder: (_, child) => Transform.scale(
      scale: _reduceMotion ? 1 : _scale.evaluate(_clock),
      transformHitTests: false,
      child: child,
    ),
  );
}
