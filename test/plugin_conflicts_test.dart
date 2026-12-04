import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/db.dart';
import 'package:skytide/plugin_conflicts.dart';
import 'package:skytide/plugin_service.dart';
import 'package:skytide/plugin_system.dart';

import 'support/sqlite_bridge.dart';

Map<String, dynamic> _manifest(String id, List<String> commands) => {
  'id': id,
  'name': id,
  'version': '1.0.0',
  'permissions': ['chat.read'],
  'hooks': ['chat.message'],
  'commands': commands,
};

Map<String, dynamic> _row(Map<String, dynamic> manifest, bool enabled) => {
  'id': manifest['id'],
  'name': manifest['name'],
  'version': manifest['version'],
  'manifest_json': jsonEncode(manifest),
  'enabled': enabled ? 1 : 0,
  'updated_at': 123,
};

final _conflict = isA<PluginConflictException>();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('declarations count both ways; shared hooks/permissions do not', () {
    final candidate = _manifest('skytide.one', ['one']);
    final other = _manifest('skytide.two', ['two']);
    PluginConflicts.check(candidate, [_row(other, true)]);
    other['conflicts'] = ['SkyTide.One'];
    PluginConflicts.check(candidate, [_row(other, false)]);
    expect(
      () => PluginConflicts.check(candidate, [_row(other, true)]),
      throwsA(_conflict),
    );
    expect(
      () => PluginConflicts.check(other, [_row(candidate, true)]),
      throwsA(_conflict),
    );
    expect(
      () => PluginConflicts.declared([
        'skytide.one',
        'SkyTide.One',
      ], 'skytide.two'),
      throwsFormatException,
    );
  });

  test(
    'enable serializes conflict checks and update preserves the old version',
    () async {
      final sqlite = SqliteBridge();
      await sqlite.open();
      addTearDown(sqlite.close);
      final system = PluginSystem.instance;
      final service = PluginService.instance;
      // No entry: these fixtures exercise the real lifecycle and SQLite checks
      // without launching a JS engine on the test host.
      final a = _row(_manifest('skytide.a', ['meme']), false);
      final b = _row(_manifest('skytide.b', ['meme']), false);
      final c = _row(_manifest('skytide.c', ['other']), false);
      for (final row in [a, b, c]) {
        await (await system.packageFor(row)).directory.create();
        await DBManager().savePlugin(row);
      }
      final one = service.setEnabled('skytide.a', true);
      final two = service.setEnabled('skytide.b', true);
      await Future.wait([
        one,
        expectLater(
          two,
          throwsA(
            _conflict.having(
              (e) => e.toString(),
              'reason',
              allOf(contains('skytide.a'), contains('/meme')),
            ),
          ),
        ),
      ]);
      expect(
        (await system.list())
            .where((row) => row['enabled'] == 1)
            .map((row) => row['id']),
        ['skytide.a'],
      );

      await service.setEnabled('skytide.a', false);
      await service.setEnabled('skytide.b', true);
      await service.setEnabled('skytide.c', true);
      final path = await Directory.systemTemp.createTemp('skytide-conflict-');
      addTearDown(() => path.delete(recursive: true));
      final bytes = utf8.encode(
        jsonEncode({
          ..._manifest('skytide.c', ['meme']),
          'version': '2.0.0',
          'entry': 'main.js',
        }),
      );
      final archive = Archive()
        ..addFile(ArchiveFile('manifest.json', bytes.length, bytes))
        ..addFile(ArchiveFile('main.js', 1, [32]));
      final file = await File(
        '${path.path}/update.zip',
      ).writeAsBytes(ZipEncoder().encode(archive));
      await expectLater(
        service.updateZip('skytide.c', file.path),
        throwsA(_conflict),
      );
      final original = (await system.list()).singleWhere(
        (r) => r['id'] == 'skytide.c',
      );
      expect(original['version'], '1.0.0');
      expect(original['enabled'], 1);
      expect(service.errors, isNot(contains('skytide.c')));
    },
  );
}
