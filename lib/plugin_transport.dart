import 'plugin_error.dart';
import 'plugin_operation.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

typedef PluginHostCall =
    Future<dynamic> Function(String method, Map<String, dynamic> args);
typedef PluginCallCancellation = void Function() Function(void Function());

/// One engine and Dart isolate per enabled plugin. Only JSON crosses the bridge.
class PluginTransport {
  final PluginHostCall host;
  final void Function()? onClosed;
  final void Function(List<dynamic>) workerEntry;
  final Duration callTimeout;
  PluginTransport(
    this.host, {
    required this.workerEntry,
    this.onClosed,
    this.callTimeout = PluginTimeouts.call,
  });
  final _pending = <int, Completer<dynamic>>{};
  final _timedOut = <int>{};
  final _port = ReceivePort();
  final _ready = Completer<void>();
  Isolate? _isolate;
  SendPort? _worker;
  int _sequence = 0;
  int _hostCalls = 0;
  bool _closed = false;
  bool _started = false;
  Object? _closeError;
  Object? get closeError => _closeError;

  Future<void> start(
    String sdk,
    String script,
    Map<String, dynamic> config,
  ) async {
    if (_started || _closed) throw StateError('插件运行环境不可重复启动');
    _started = true;
    _port.listen((dynamic message) {
      if (message is SendPort) {
        _worker = message;
        return;
      }
      if (message is! Map) return;
      if (message['type'] == 'ready') {
        if (!_ready.isCompleted) _ready.complete();
      } else if (message['type'] == 'fatal') {
        _fail(StateError(message['error'].toString()));
      } else if (message['type'] == 'result') {
        final data = message['data'] as Map;
        _timedOut.remove(data['id']);
        final completer = _pending.remove(data['id']);
        if (data['error'] != null) {
          completer?.completeError(StateError(data['error'].toString()));
        } else {
          completer?.complete(data['value']);
        }
      } else if (message['type'] == 'host') {
        unawaited(_host(message['data'] as Map));
      }
    });
    // Attach an error listener before startup so even a native-loader Dart error
    // completes the startup future instead of leaving a hanging enabled plugin.
    final errors = ReceivePort();
    _errors = errors;
    errors.listen((dynamic error) => _fail(StateError('插件运行环境异常：$error')));
    final exits = ReceivePort();
    _exits = exits;
    exits.listen((_) {
      if (!_closed) _fail(PluginEnvironmentError('插件运行环境意外退出'));
    });
    try {
      await Future.wait<void>([
        Isolate.spawn(
          workerEntry,
          [_port.sendPort, sdk, script, config],
          onError: errors.sendPort,
          onExit: exits.sendPort,
          errorsAreFatal: true,
        ).then((isolate) {
          _isolate = isolate;
          if (_closed) isolate.kill(priority: Isolate.immediate);
        }),
        _ready.future,
      ], eagerError: true).timeout(PluginTimeouts.startup);
    } catch (error) {
      close(error);
      rethrow;
    }
  }

  ReceivePort? _errors;
  ReceivePort? _exits;

  Future<void> _host(Map data) async {
    if (_closed) return;
    if (_hostCalls >= 64) {
      _fail(StateError('插件并发宿主请求超过 64'));
      return;
    }
    _hostCalls++;
    try {
      final value = await host(
        data['method'] as String,
        Map<String, dynamic>.from(data['args'] as Map),
      );
      final encoded = jsonEncode(value);
      if (encoded.length > 1024 * 1024) {
        throw StateError('宿主响应超过 1 MB');
      }
      final result = jsonDecode(encoded);
      if (!_closed) _worker?.send({'resolve': data['id'], 'value': result});
    } catch (error) {
      if (!_closed)
        _worker?.send({'resolve': data['id'], 'error': pluginHostError(error)});
    } finally {
      _hostCalls--;
    }
  }

  Future<dynamic> call(
    String kind,
    String name,
    dynamic payload, {
    PluginCallCancellation? onCancel,
  }) async {
    if (_closed || _worker == null) throw StateError('插件未运行');
    if (_pending.length >= 32) {
      // Recycle only when every slot is occupied by already-expired calls.
      if (_timedOut.length == _pending.length) {
        final error = StateError('插件未完成的超时调用已占满运行环境');
        _fail(error);
        throw error;
      }
      throw StateError('插件调用过多');
    }
    final id = ++_sequence;
    final completer = Completer<dynamic>();
    _pending[id] = completer;
    try {
      _worker!.send({'id': id, 'kind': kind, 'name': name, 'payload': payload});
    } catch (e) {
      // SendPort.send throws synchronously for unsendable types. Remove the
      // pending entry immediately so the slot is not held until the call deadline.
      _pending.remove(id);
      rethrow;
    }
    void Function()? unsubscribe;
    try {
      unsubscribe = onCancel?.call(() {
        _pending.remove(id)?.completeError(const PluginOperationCancelled());
      });
      return await (kind == 'event' && name == 'chat.reply.before'
          ? completer.future
          : completer.future.timeout(callTimeout));
    } on TimeoutException {
      // Timeout does not cancel JS. Keep the slot until its actual reply.
      if (_pending.containsKey(id)) _timedOut.add(id);
      throw TimeoutException('插件调用超时：$kind/$name', callTimeout);
    } finally {
      unsubscribe?.call();
      if (!_timedOut.contains(id)) _pending.remove(id);
    }
  }

  bool get closed => _closed;

  void _fail(Object error) {
    close(error);
  }

  void close([Object? error]) {
    if (_closed) return;
    _closeError = error;
    _closed = true;
    if (_started && !_ready.isCompleted) {
      _ready.completeError(error ?? StateError('插件启动已取消'));
    }
    _worker?.send({'close': true});
    // Give dispose a turn, then terminate a worker even if JS never yields.
    final isolate = _isolate;
    if (isolate != null) {
      Timer(
        const Duration(seconds: 2),
        () => isolate.kill(priority: Isolate.immediate),
      );
    }
    _port.close();
    _errors?.close();
    _exits?.close();
    for (final completer in _pending.values) {
      completer.completeError(error ?? StateError('插件已停止'));
    }
    _pending.clear();
    _timedOut.clear();
    onClosed?.call();
  }
}
