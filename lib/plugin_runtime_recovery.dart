import 'dart:async';

/// Retry only runtimes that previously became ready, not invalid installs.
/// Uses a monotonic clock so wall-clock adjustments cannot exhaust the budget.
class PluginRuntimeRecovery {
  PluginRuntimeRecovery({Duration Function()? elapsed})
    : _elapsed = elapsed ?? _monotonic();

  static Duration Function() _monotonic() {
    final clock = Stopwatch()..start();
    return () => clock.elapsed;
  }

  static const _stablePeriod = Duration(minutes: 5);
  static const _delays = [
    Duration(seconds: 2),
    Duration(seconds: 10),
    Duration(seconds: 30),
  ];
  final Duration Function() _elapsed;
  final _attempts = <String, int>{};
  final _startedAt = <String, Duration>{};
  final _retryAt = <String, Duration>{};
  final _timers = <String, Timer>{};

  void started(String id) {
    _timers.remove(id)?.cancel();
    _retryAt.remove(id);
    _startedAt[id] = _elapsed();
  }

  /// Returns false when the retry budget has been exhausted.
  bool interrupted(String id, {void Function(bool Function() claim)? onDue}) {
    final now = _elapsed();
    final started = _startedAt.remove(id);
    if (started != null && now - started >= _stablePeriod) {
      _attempts.remove(id);
    }
    final attempt = _attempts[id] ?? 0;
    _timers.remove(id)?.cancel();
    _retryAt.remove(id);
    if (attempt >= _delays.length) return false;
    final delay = _delays[attempt];
    _retryAt[id] = now + delay;
    if (onDue != null) {
      late final Timer timer;
      timer = Timer(delay, () {
        // Claim only once and only inside the caller's lifecycle lock. A
        // queued callback must not consume a newer generation's retry.
        onDue(() => identical(_timers[id], timer) && _take(id));
      });
      _timers[id] = timer;
    }
    return true;
  }

  bool takeIfDue(String id) {
    final due = _retryAt[id];
    if (due == null || _elapsed() < due) return false;
    return _take(id);
  }

  bool _take(String id) {
    _timers.remove(id)?.cancel();
    _retryAt.remove(id);
    _attempts.update(id, (count) => count + 1, ifAbsent: () => 1);
    return true;
  }

  void reset(String id) {
    _timers.remove(id)?.cancel();
    _attempts.remove(id);
    _startedAt.remove(id);
    _retryAt.remove(id);
  }
}
