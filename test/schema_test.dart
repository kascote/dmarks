import 'dart:io';

import 'package:dmarks/dmarks.dart';
import 'package:dmarks/src/db/database.dart';
import 'package:dmarks/src/db/schema.dart';
import 'package:dmarks/src/paths.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  late String path;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('dmarks_schema_');
    path = '${dir.path}/dmarks.db';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  final now = DateTime.utc(2026, 12, 7, 10, 30, 5);
  DateTime clock() => now;
  const v2 = 'CREATE TABLE extra (x INTEGER) STRICT';

  int version(Database db) => db.userVersion;
  List<String> tables(Database db) => [
    for (final row in db.select("SELECT name FROM sqlite_schema WHERE type = 'table' ORDER BY name"))
      row['name'] as String,
  ];

  test('a new database gets the whole schema, marked as dmarks, and no backup', () {
    final db = openDatabase(path, clock: clock);
    addTearDown(db.close);
    expect(version(db), migrations.length);
    expect(db.select('PRAGMA application_id').single.values.single, applicationId);
    expect(tables(db), containsAll(['bookmarks', 'tags', 'bookmark_tags']));
    expect(Directory('${dir.path}/backups').existsSync(), isFalse);
  });

  test('reopening a current database changes nothing', () {
    openDatabase(path).close();
    final db = openDatabase(path);
    addTearDown(db.close);
    expect(version(db), migrations.length);
    expect(Directory('${dir.path}/backups').existsSync(), isFalse);
  });

  test('an older database is copied to backups/, then migrated', () {
    openDatabase(path, clock: clock)
      ..execute("INSERT INTO bookmarks (url, created_at, updated_at) VALUES ('https://a.example/', 1, 1)")
      ..close();

    final db = openDatabase(path, migrations: [...migrations, v2], clock: clock);
    addTearDown(db.close);
    expect(version(db), migrations.length + 1);
    expect(tables(db), contains('extra'));

    final backup = '${dir.path}/backups/dmarks-v${migrations.length}-20261207T103005Z.db';
    final copy = sqlite3.open(backup);
    addTearDown(copy.close);
    expect(version(copy), migrations.length);
    expect(copy.select('SELECT url FROM bookmarks').single['url'], 'https://a.example/');
  });

  test('a failing step rolls the whole migration back', () {
    openDatabase(path).close();
    expect(() => openDatabase(path, migrations: [...migrations, v2, 'NOT SQL']), throwsA(isA<SqliteException>()));
    final db = openDatabase(path);
    addTearDown(db.close);
    expect(version(db), migrations.length);
    expect(tables(db), isNot(contains('extra')));
  });

  test('a database from a newer dmarks is refused, untouched', () {
    openDatabase(path, migrations: [...migrations, v2]).close();
    expect(
      () => openDatabase(path),
      throwsA(
        isA<DatabaseTooNew>()
            .having((e) => e.found, 'found', migrations.length + 1)
            .having((e) => e.message, 'message', contains('Upgrade dmarks')),
      ),
    );
  });

  test("another program's SQLite file is refused", () {
    sqlite3.open(path)
      ..execute('CREATE TABLE notes (x TEXT)')
      ..close();
    expect(() => openDatabase(path), throwsA(isA<NotADmarksDatabase>()));
  });

  test('the CLI reports an unusable database in plain words', () async {
    openDatabase(path, migrations: [...migrations, v2]).close();
    expect(await runCli(['serve', '--port', '0', '--db', path]), 1);
  });

  test('migration backup file and timestamp', () {
    final paths = DmarksPaths(home: '/h');
    expect(paths.migrationBackupFile('/a/b/my.db', 3, now), '/a/b/backups/my-v3-20261207T103005Z.db');
    expect(paths.migrationBackupFile('/a/b/data', 1, now), '/a/b/backups/data-v1-20261207T103005Z.db');
    expect(paths.backupFile('/a/b/my.db', now), '/a/b/backups/my-20261207T103005Z.db');
    expect(timestamp(DateTime.utc(2027, 1, 2, 3, 4, 5)), '20270102T030405Z');
  });

  test('schema rules: STRICT types, flags 0/1, foreign keys cascade', () {
    final db = openMemoryDatabase();
    addTearDown(db.close);
    expect(
      () => db.execute("INSERT INTO bookmarks (url, created_at, updated_at) VALUES ('u', 'today', 1)"),
      throwsA(isA<SqliteException>()),
    );
    expect(
      () => db.execute("INSERT INTO bookmarks (url, to_read, created_at, updated_at) VALUES ('u', 2, 1, 1)"),
      throwsA(isA<SqliteException>()),
    );
    db
      ..execute("INSERT INTO bookmarks (url, created_at, updated_at) VALUES ('u', 1, 1)")
      ..execute("INSERT INTO tags (name) VALUES ('t')")
      ..execute('INSERT INTO bookmark_tags VALUES (1, 1)')
      ..execute('DELETE FROM bookmarks');
    expect(db.select('SELECT * FROM bookmark_tags'), isEmpty);
    expect(() => db.execute('INSERT INTO bookmark_tags VALUES (9, 1)'), throwsA(isA<SqliteException>()));
  });
}
