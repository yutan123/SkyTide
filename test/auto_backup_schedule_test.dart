import 'package:flutter_test/flutter_test.dart';
import 'package:skytide/auto_backup_service.dart';

void main() {
  final now = DateTime(2026, 11, 30, 14, 3, 7, 9);

  test(
    'uses a dated name with the full local time, not a shared daily name',
    () {
      expect(
        automaticBackupFileName(now),
        'SkyTide-backup-2026-11-30_140307009.zip',
      );
      expect(
        automaticBackupFileName(now.add(const Duration(seconds: 1))),
        isNot(automaticBackupFileName(now)),
      );
    },
  );

  test(
    'uses an already-published backup when the success marker was not saved',
    () {
      expect(
        automaticBackupIsDue(
          now: now,
          days: 2,
          last: 0,
          published: [
            {
              'date': '2026-11-28',
              'created': now
                  .subtract(const Duration(hours: 47))
                  .millisecondsSinceEpoch,
            },
          ],
        ),
        isFalse,
      );
    },
  );

  test('does not repeat automatic backup on the same local day', () {
    expect(
      automaticBackupIsDue(
        now: now,
        days: 1,
        last: 0,
        published: [
          {'date': '2026-11-30', 'created': 0},
        ],
      ),
      isFalse,
    );
  });

  test('creates a new backup once both records are outside the interval', () {
    final due = now.subtract(const Duration(days: 2)).millisecondsSinceEpoch;
    expect(
      automaticBackupIsDue(
        now: now,
        days: 2,
        last: due,
        published: [
          {'date': '2026-11-28', 'created': due},
        ],
      ),
      isTrue,
    );
    expect(automaticBackupIsDue(now: now, days: 2, last: due + 1), isFalse);
  });

  test('a fresh install waits an entire interval, even across midnight', () {
    final start = now.millisecondsSinceEpoch;
    bool dueAfter(Duration offset) => automaticBackupIsDue(
      now: now.add(offset),
      days: 2,
      last: 0,
      enabledSince: start,
    );
    expect(dueAfter(Duration.zero), isFalse);
    expect(dueAfter(const Duration(days: 1)), isFalse);
    expect(
      dueAfter(const Duration(days: 2) - const Duration(milliseconds: 1)),
      isFalse,
    );
    expect(dueAfter(const Duration(days: 2)), isTrue);
  });

  test('re-enabling starts a new cycle despite older successful backups', () {
    final before = {'enabled': true, 'enabledSince': 1};
    final disabled = autoBackupSettingsForSave(before, {
      ...before,
      'enabled': false,
    }, now);
    expect(disabled['enabledSince'], isNull);
    final enabled = autoBackupSettingsForSave(disabled, {
      ...disabled,
      'enabled': true,
    }, now);
    expect(enabled['enabledSince'], now.millisecondsSinceEpoch);
    expect(
      automaticBackupIsDue(
        now: now,
        days: 1,
        last: now.subtract(const Duration(days: 10)).millisecondsSinceEpoch,
        enabledSince: enabled['enabledSince'] as int,
      ),
      isFalse,
    );
  });

  test('editing other options preserves the persisted activation time', () {
    final saved = {'enabled': true, 'enabledSince': now.millisecondsSinceEpoch};
    final edited = autoBackupSettingsForSave(saved, {
      'enabled': true,
      'days': 1,
      'keep': 5,
    }, now.add(const Duration(hours: 12)));
    expect(edited['enabledSince'], saved['enabledSince']);
    expect(edited['days'], 1);
    expect(edited['keep'], 5);
  });
}
