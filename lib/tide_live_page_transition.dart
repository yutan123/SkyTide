import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Live glass reads the pixels already painted behind it. A route-wide
/// opacity save layer or a route snapshot isolates it from those pixels.
/// Slide both routes on the same curve without either of those layers.
class TideLivePageTransition extends PageTransitionsBuilder {
  const TideLivePageTransition({this.androidPredictiveBack = false});

  final bool androidPredictiveBack;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return _LiveRouteSlide(
      route: route,
      androidPredictiveBack: androidPredictiveBack,
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      child: child,
    );
  }
}

class _LiveRouteSlide extends StatefulWidget {
  const _LiveRouteSlide({
    required this.route,
    required this.androidPredictiveBack,
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  final PageRoute<dynamic> route;
  final bool androidPredictiveBack;
  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  State<_LiveRouteSlide> createState() => _LiveRouteSlideState();
}

class _LiveRouteSlideState extends State<_LiveRouteSlide>
    with WidgetsBindingObserver {
  bool _dragAccepted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent event) {
    final route = widget.route;
    if (!widget.androidPredictiveBack ||
        MediaQuery.disableAnimationsOf(context) ||
        event.isButtonEvent ||
        !route.isCurrent ||
        !route.popGestureEnabled) {
      return false;
    }
    _dragAccepted = true;
    route.handleStartBackGesture(progress: 1 - event.progress);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent event) {
    if (_dragAccepted) {
      widget.route.handleUpdateBackGestureProgress(
        progress: 1 - event.progress,
      );
    }
  }

  @override
  void handleCancelBackGesture() {
    if (!_dragAccepted) return;
    _dragAccepted = false;
    widget.route.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    if (!_dragAccepted) return;
    _dragAccepted = false;
    final route = widget.route;
    final navigator = route.navigator;
    if (navigator == null) return;
    final animation = route.animation;
    // The default predictive commit restarts the reverse animation from 1
    // for its own shared-element transition. Our slide is already following
    // the route's progress, so complete the pop from the dragged position.
    if (route.isCurrent) navigator.pop();
    if (animation?.status != AnimationStatus.reverse) {
      navigator.didStopUserGesture();
      return;
    }
    void finish(AnimationStatus status) {
      if (status.isAnimating) return;
      animation!.removeStatusListener(finish);
      if (navigator.mounted) navigator.didStopUserGesture();
    }

    animation!.addStatusListener(finish);
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    final gesture = widget.route.navigator?.userGestureInProgressNotifier;
    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.animation,
        widget.secondaryAnimation,
        gesture,
      ]),
      child: widget.child,
      builder: (context, child) {
        // Linear during the gesture so the page follows the finger.
        final curve = (gesture?.value ?? false)
            ? Curves.linear
            : Curves.easeInOutCubic;
        final enter = curve.transform(widget.animation.value.clamp(0.0, 1.0));
        final leave = curve.transform(
          widget.secondaryAnimation.value.clamp(0.0, 1.0),
        );
        return FractionalTranslation(
          translation: Offset(1 - enter - leave, 0),
          child: child,
        );
      },
    );
  }
}
