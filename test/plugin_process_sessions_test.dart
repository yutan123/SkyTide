import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/plugin_process_entry.dart';

void _worker(List<dynamic> initial) {
  final parent = initial[0] as SendPort;
  if (initial[2] == 'crash') throw StateError('worker crashed');
  final owner = (initial[3] as Map)['owner'];
  final port = ReceivePort();
  parent.send(port.sendPort);
  if (initial[2] != 'wait') parent.send({'type': 'ready'});
  port.listen((dynamic message) {
    if (message['close'] == true || message['name'] == 'exit') {
      port.close();
    } else if (message.containsKey('resolve')) {
      parent.send({
        'type': 'result',
        'data': {'id': message['resolve'], 'value': message['value']},
      });
    } else if (message['name'] == 'host') {
      parent.send({
        'type': 'host',
        'data': {
          'id': message['id'],
          'method': 'echo',
          'args': {'owner': owner},
        },
      });
    } else {
      parent.send({
        'type': 'result',
        'data': {'id': message['id'], 'value': owner},
      });
    }
  });
}

Map<String, dynamic> _start(String token, [String script = '']) => {
  'op': 'start',
  'token': token,
  'sdk': '',
  'script': script,
  'config': {'owner': token},
};

Map<String, dynamic> _call(String token, String name) => {
  'op': 'call',
  'token': token,
  'id': 1,
  'kind': 'tool',
  'name': name,
};

void main() {
  test('12 workers share a router but never share RPC IDs or state', () async {
    final events = <Map<String, dynamic>>[];
    late final PluginProcessSessions sessions;
    sessions = PluginProcessSessions((event) async {
      events.add(event);
      if (event['type'] == 'host') {
        await sessions.handle({
          'op': 'resolve',
          'id': event['id'],
          'token': event['token'],
          'value': event['args']['owner'],
        });
      }
    }, workerEntry: _worker);
    final tokens = [for (var i = 0; i < 12; i++) 'plugin-$i'];
    addTearDown(() async {
      for (final token in tokens) {
        await sessions.handle({'op': 'close', 'token': token});
      }
    });
    await Future.wait(tokens.map((token) => sessions.handle(_start(token))));
    expect(events.where((e) => e['type'] == 'ready'), hasLength(12));
    await Future.wait(
      tokens.map((token) => sessions.handle(_call(token, 'host'))),
    );
    final results = events.where((e) => e['type'] == 'result');
    expect(results, hasLength(12));
    for (final event in results) {
      expect(event['value'], event['token']);
      expect(event['id'], 1);
    }

    await sessions.handle(_start('crashing', 'crash'));
    expect(events.last, containsPair('type', 'fatal'));
    expect(events.last, containsPair('token', 'crashing'));
    await sessions.handle({'op': 'close', 'token': 'crashing'});
    await sessions.handle({'op': 'close', 'token': tokens.first});
    await sessions.handle(_call(tokens.first, 'echo'));
    expect(events.last['token'], 'crashing');
    await sessions.handle(_call(tokens.last, 'echo'));
    expect(events.last['value'], tokens.last);
  });

  test('closing during boot cancels only that worker', () async {
    final events = <Map<String, dynamic>>[];
    final sessions = PluginProcessSessions(
      (event) async => events.add(event),
      workerEntry: _worker,
    );
    final starting = sessions.handle(_start('cancelled', 'wait'));
    await sessions.handle({'op': 'close', 'token': 'cancelled'});
    await starting.timeout(const Duration(seconds: 2));
    expect(events, isEmpty);
    await sessions.handle(_start('next'));
    expect(events.single, containsPair('token', 'next'));
    await sessions.handle({'op': 'close', 'token': 'next'});
  });
}
