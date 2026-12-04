import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'plugin_error.dart';
import 'plugin_operation.dart';
import 'plugin_runtime.dart' show pluginWorker;
import 'plugin_transport.dart';

/// Invoked only by PluginProcessService in a dedicated Android process.
@pragma('vm:entry-point')
Future<void> pluginProcessMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('skytide.plugin.worker');
  final sessions = PluginProcessSessions(
    (event) => channel.invokeMethod<void>('event', jsonEncode(event)),
    workerEntry: pluginWorker,
  );
  channel.setMethodCallHandler((call) async {
    if (call.method == 'command') {
      await sessions.handle(jsonDecode(call.arguments as String) as Map);
    }
  });
  await channel.invokeMethod<void>('boot');
}

/// Route all IPC by the native session token, not by per-worker RPC sequence.
class PluginProcessSessions {
  PluginProcessSessions(this._emit, {required this.workerEntry});

  final Future<void> Function(Map<String, dynamic>) _emit;
  final void Function(List<dynamic>) workerEntry;
  final _sessions = <String, _Session>{};

  Future<void> handle(Map message) async {
    final token = message['token'] as String;
    switch (message['op']) {
      case 'start':
        if (_sessions.containsKey(token)) return;
        late final _Session session;
        session = _Session(workerEntry, (event) {
          if (!identical(_sessions[token], session))
            return Future<void>.value();
          return _emit({...event, 'token': token});
        });
        _sessions[token] = session;
        await session.start(message);
      case 'close':
        _sessions.remove(token)?.close();
      case 'call':
      case 'resolve':
        await _sessions[token]?.handle(message);
    }
  }
}

class _Session {
  _Session(void Function(List<dynamic>) workerEntry, this._emit) {
    _runtime = PluginTransport(
      _hostCall,
      workerEntry: workerEntry,
      onClosed: () {
        if (_started && !_closed) {
          unawaited(
            _fatal(_runtime.closeError ?? PluginEnvironmentError('插件执行环境已退出')),
          );
        }
      },
    );
  }

  final Future<void> Function(Map<String, dynamic>) _emit;
  final _hosts = <int, Completer<dynamic>>{};
  late final PluginTransport _runtime;
  var _sequence = 0;
  var _started = false;
  var _closed = false;

  Future<dynamic> _hostCall(String method, Map<String, dynamic> args) async {
    if (_closed) throw StateError('插件已停止');
    if (_hosts.length >= 64) throw StateError('插件宿主请求过多');
    final id = ++_sequence;
    final pending = Completer<dynamic>();
    _hosts[id] = pending;
    final response = pending.future.timeout(PluginTimeouts.host);
    try {
      final values = await Future.wait<dynamic>([
        Future<void>.sync(
          () =>
              _emit({'type': 'host', 'id': id, 'method': method, 'args': args}),
        ),
        response,
      ], eagerError: true);
      return values[1];
    } finally {
      _hosts.remove(id);
    }
  }

  Future<void> start(Map boot) async {
    try {
      await _runtime.start(
        boot['sdk'] as String,
        boot['script'] as String,
        Map<String, dynamic>.from(boot['config'] as Map),
      );
      if (_closed) return;
      if (_runtime.closed) {
        throw _runtime.closeError ?? PluginEnvironmentError('插件执行环境已退出');
      }
      _started = true;
      await _emit({'type': 'ready'});
    } catch (error) {
      if (!_closed) await _fatal(error);
    }
  }

  Future<void> _fatal(Object error) async {
    try {
      await _emit({
        'type': 'fatal',
        'error': error.toString(),
        if (error is PluginEnvironmentError) 'environment': true,
      });
    } catch (_) {
      // The Android owner may already have been detached.
    } finally {
      close();
    }
  }

  Future<void> handle(Map message) async {
    if (_closed) return;
    if (message['op'] == 'resolve') {
      final pending = _hosts.remove(message['id']);
      if (message['error'] != null) {
        pending?.completeError(StateError(message['error'].toString()));
      } else {
        pending?.complete(message['value']);
      }
    } else if (message['op'] == 'call') {
      final result = <String, dynamic>{'type': 'result', 'id': message['id']};
      try {
        result['value'] = await _runtime.call(
          message['kind'] as String,
          message['name'] as String,
          message['payload'],
        );
      } catch (error) {
        result['error'] = error.toString();
      }
      if (!_closed) await _emit(result);
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    for (final pending in _hosts.values) {
      pending.completeError(StateError('插件已停止'));
    }
    _hosts.clear();
    _runtime.close();
  }
}
