import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TideHaptics {
  TideHaptics._();
  static bool _enabled = true;
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _enabled =
        (await SharedPreferences.getInstance()).getBool(
          'tide_haptics_enabled',
        ) ??
        true;
    _loaded = true;
  }

  static Future<void> setEnabled(bool value) async {
    _enabled = value;
    _loaded = true;
    await (await SharedPreferences.getInstance()).setBool(
      'tide_haptics_enabled',
      value,
    );
  }

  static const MethodChannel _channel = MethodChannel('skytide.native.channel');

  static Future<void> _impact(
    int duration,
    int amplitude,
    Future<void> Function() fallback,
  ) async {
    if (!_enabled) return;
    try {
      if (await _channel.invokeMethod<bool>('vibrate', {
            'duration': duration,
            'amplitude': amplitude,
          }) ==
          true) {
        return;
      }
    } catch (_) {
      // The native channel may not exist on this platform.
    }
    if (!_enabled) return;
    try {
      await fallback();
    } catch (_) {
      // Haptics are optional; never interrupt the action itself.
    }
  }

  static void tap() => _impact(18, 105, HapticFeedback.selectionClick);
  static void selection() => _impact(16, 90, HapticFeedback.selectionClick);
  static void confirm() => _impact(30, 145, HapticFeedback.lightImpact);
  static void warning() => _impact(44, 175, HapticFeedback.mediumImpact);
  static void error() => _impact(70, 220, HapticFeedback.heavyImpact);
  static void longPress() => _impact(38, 155, HapticFeedback.mediumImpact);
}
