import 'dart:io';

import 'package:dmarks/src/db/database.dart';
import 'package:dmarks/src/paths.dart';
import 'package:test/test.dart';

void main() {
  group('DmarksPaths', () {
    String db({String? flag, Map<String, String> env = const {}}) =>
        DmarksPaths.fromEnvironment(env).database(flag: flag);

    test('--db wins over the environment', () {
      expect(db(flag: '/a/flag.db', env: {'DMARKS_DB': '/a/env.db', 'HOME': '/h'}), '/a/flag.db');
    });

    test(r'$DMARKS_DB wins over the default', () {
      expect(db(env: {'DMARKS_DB': '/a/env.db', 'HOME': '/h'}), '/a/env.db');
    });

    test('defaults to ~/.dmarks/dmarks.db', () {
      expect(db(env: {'HOME': '/h'}), '/h/.dmarks/dmarks.db');
    });

    test('empty values are ignored', () {
      expect(db(flag: '', env: {'DMARKS_DB': '', 'HOME': '/h'}), '/h/.dmarks/dmarks.db');
    });

    test('a relative path becomes absolute', () {
      expect(db(flag: 'rel.db'), '${Directory.current.path}/rel.db');
    });

    test('without HOME, only what needs it is an error', () {
      final paths = DmarksPaths.fromEnvironment(const {});
      expect(paths.database(flag: '/a/x.db'), '/a/x.db');
      expect(paths.database, throwsStateError);
      expect(() => paths.serverLog, throwsStateError);
    });

    test('the log and the launch agent', () {
      final paths = DmarksPaths(home: '/h');
      expect(paths.serverLog, '/h/.dmarks/dmarks.log');
      expect(paths.launchAgent('local.dmarks'), '/h/Library/LaunchAgents/local.dmarks.plist');
    });
  });

  group('openDatabase', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('dmarks_db_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('creates the directory and opens in WAL mode with foreign keys', () {
      final path = '${dir.path}/nested/dmarks.db';
      final db = openDatabase(path);
      addTearDown(db.close);
      expect(File(path).existsSync(), isTrue);
      expect(db.select('PRAGMA journal_mode').single.values.single, 'wal');
      expect(db.select('PRAGMA foreign_keys').single.values.single, 1);
      expect(db.select('PRAGMA busy_timeout').single.values.single, busyTimeout.inMilliseconds);
    });

    test('a second connection can write while the first is open', () {
      final path = '${dir.path}/dmarks.db';
      final a = openDatabase(path);
      final b = openDatabase(path);
      addTearDown(() {
        a.close();
        b.close();
      });
      a.execute('CREATE TABLE t (x INTEGER)');
      b.execute('INSERT INTO t VALUES (1)');
      expect(a.select('SELECT count(*) AS n FROM t').single['n'], 1);
    });
  });

  test('the bundled SQLite is loaded, not the system one', () {
    final db = openMemoryDatabase();
    addTearDown(db.close);
    final options = db.select('PRAGMA compile_options').map((row) => row.values.single).toSet();
    // Options of package:sqlite3's own build (its doc/hook.md).
    expect(options, containsAll(['ENABLE_FTS5', 'DQS=0', 'OMIT_TCL_VARIABLE']));
    expect(sqliteVersion, db.select('SELECT sqlite_version() AS v').single['v']);
  });
}
