import 'package:flutter/material.dart';

import 'tide_button_feedback.dart';
import 'tide_haptics.dart';

/// Future-task buttons share the system's jelly press, including keyboard
/// activation and disabled states.
class FutureTaskButton extends StatelessWidget {
  const FutureTaskButton({
    super.key,
    required this.child,
    this.onPressed,
    this.color,
    this.foregroundColor,
    this.tooltip,
  });
  final Widget child;
  final VoidCallback? onPressed;
  final Color? color, foregroundColor;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final action = onPressed;
    final button = TextButton(
      onPressed: action == null
          ? null
          : () {
              TideHaptics.tap();
              action();
            },
      style: tideJellyButtonStyle(Theme.of(context).colorScheme.primary).merge(
        TextButton.styleFrom(
          foregroundColor: foregroundColor,
          backgroundColor: color,
          disabledBackgroundColor: color?.withValues(alpha: .35),
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          enableFeedback: false,
        ),
      ),
      child: child,
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}
