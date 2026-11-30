import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/plugin_process_transport.dart';
import 'package:skytide/plugin_runtime_recovery.dart';

import 'plugin_process_transport_check.dart' show Bridge;

void main() {
  late Duration now;
  late PluginRuntimeRecovery recovery;
  const id = 'demo';
  void pass(int seconds) => now += Duration(seconds: seconds);

  setUp(() {
    now = Duration.zero;
    recovery = PluginRuntimeRecovery(elapsed: () => now);
  });

  testWidgets('interruptions schedule retries without initialization', (
    tester,
  ) async {
    var attempts = 0;
    final claims = <bool>[];
    void retry(bool Function() claim) {
      claims.addAll([claim(), claim()]);
      attempts++;
      recovery.interrupted(id, onDue: retry);
    }

    recovery.started(id);
    recovery.interrupted(id, onDue: retry);
    await tester.pump(const Duration(seconds: 1));
    expect(attempts, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(attempts, 1);
    await tester.pump(const Duration(seconds: 10));
    expect(attempts, 2);
    await tester.pump(const Duration(seconds: 30));
    expect(attempts, 3);
    await tester.pump(const Duration(minutes: 1));
    expect(attempts, 3);
    expect(claims, [true, false, true, false, true, false]);
  });

  testWidgets('reset invalidates a retry already queued for the lock', (
    tester,
  ) async {
    bool Function()? queued;
    recovery.started(id);
    recovery.interrupted(id, onDue: (claim) => queued = claim);
    await tester.pump(const Duration(seconds: 2));
    expect(queued, isNotNull);
    recovery.reset(id);
    recovery.started(id);
    var replacementStarted = false;
    recovery.interrupted(id, onDue: (claim) => replacementStarted = claim());
    expect(queued!(), isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(replacementStarted, isTrue);
  });

  test(
    'only an interrupted runtime gets a retry; failures back off and stop',
    () {
      expect(recovery.takeIfDue(id), isFalse);
      recovery.started(id);
      expect(recovery.interrupted(id), isTrue);
      for (final delay in [2, 10, 30]) {
        pass(delay - 1);
        expect(recovery.takeIfDue(id), isFalse);
        pass(1);
        expect(recovery.takeIfDue(id), isTrue);
        expect(recovery.takeIfDue(id), isFalse);
        expect(recovery.interrupted(id), delay != 30);
      }
      pass(600);
      expect(recovery.takeIfDue(id), isFalse);
      expect(recovery.takeIfDue('other'), isFalse);
    },
  );

  test(
    'a stable runtime gets a fresh budget; disabling cancels pending work',
    () {
      recovery.started(id);
      expect(recovery.interrupted(id), isTrue);
      pass(2);
      expect(recovery.takeIfDue(id), isTrue);
      recovery.started(id);
      pass(300);
      expect(recovery.interrupted(id), isTrue);
      pass(2);
      expect(recovery.takeIfDue(id), isTrue);
      recovery.started(id);
      expect(recovery.interrupted(id), isTrue);
      recovery.reset(id);
      pass(60);
      expect(recovery.takeIfDue(id), isFalse);
    },
  );

  test(
    'a lost process rejects the old invocation and a new session can call',
    () async {
      final bridge = Bridge();
      late final PluginProcessTransport first;
      Object? reported;
      first = PluginProcessTransport(
        (_, args) async => args,
        bridge: bridge,
        pluginId: id,
        onClosed: () {
          reported = first.closeError;
          recovery.interrupted(id);
        },
      );
      await first.start('sdk', 'script', {});
      recovery.started(id);
      final oldToken = bridge.opens.single['token'] as String;
      final pending = first.call('tool', 'echo', {});
      final rejected = expectLater(
        pending,
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Binder disconnected',
          ),
        ),
      );
      bridge.event(oldToken, {'type': 'fatal', 'error': 'Binder disconnected'});
      await rejected;
      expect(first.closed, isTrue);
      expect(reported.toString(), contains('Binder disconnected'));
      pass(2);
      expect(recovery.takeIfDue(id), isTrue);

      final next = PluginProcessTransport(
        (_, args) async => args,
        bridge: bridge,
        pluginId: id,
      );
      addTearDown(next.close);
      await next.start('sdk', 'script', {});
      recovery.started(id);
      final newToken = bridge.opens.last['token'] as String;
      expect(newToken, isNot(oldToken));
      final response = next.call('tool', 'echo', {});
      final requestId = bridge.calls.last['id'];
      bridge.event(oldToken, {
        'type': 'result',
        'id': requestId,
        'value': 'stale',
      });
      bridge.event(newToken, {
        'type': 'result',
        'id': requestId,
        'value': 'fresh',
      });
      expect(await response, 'fresh');
      expect(next.closeError, isNull);
      expect(bridge.calls, hasLength(2)); // No replay of the interrupted call.
    },
  );
}
