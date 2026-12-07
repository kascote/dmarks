import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import '../paths.dart';
import 'backup.dart';
import 'schema.dart' as schema;

/// How long a connection waits for another one's write lock before failing
/// with `SQLITE_BUSY`.
const busyTimeout = Duration(seconds: 5);

/// A file that cannot be opened as this version's database.
sealed class DatabaseOpenError implements Exception {
  const new(this.path);

  final String path;

  String get message;

  @override
  String toString() => message;
}

/// Written by a newer dmarks: its schema version is past [known].
final class DatabaseTooNew extends DatabaseOpenError {
  const new(super.path, this.found, this.known);

  final int found;
  final int known;

  @override
  String get message =>
      'Database $path has schema version $found, but this dmarks only knows up to $known. Upgrade dmarks.';
}

/// A SQLite file some other program made.
final class NotADmarksDatabase extends DatabaseOpenError {
  const new(super.path);

  @override
  String get message => '$path is not a dmarks database.';
}

/// Opens (creating it and its directory if needed) the database at [path]
/// and brings its schema up to date.
///
/// WAL mode and a busy timeout let the CLI read and write while `serve` holds
/// the same file open; foreign keys are on for every connection. Before an
/// existing database is migrated, a copy goes where [paths] says
/// (default: from the process's environment).
///
/// Throws a [DatabaseOpenError] for a file this version cannot use.
Database openDatabase(
  String path, {
  List<String> migrations = schema.migrations,
  DateTime Function() clock = DateTime.now,
  DmarksPaths? paths,
}) {
  File(path).parent.createSync(recursive: true);
  final db = sqlite3.open(path);
  try {
    configure(db, wal: true);
    final from = _checkVersion(db, path, migrations.length);
    if (from > 0 && from < migrations.length) {
      backupDatabase(db, (paths ?? DmarksPaths.fromEnvironment()).migrationBackupFile(path, from, clock()));
    }
    migrate(db, migrations);
  } on Object {
    db.close();
    rethrow;
  }
  return db;
}

/// Opens an in-memory database configured and migrated like [openDatabase],
/// for tests.
Database openMemoryDatabase() => migrate(configure(sqlite3.openInMemory(), wal: false));

/// Applies the per-connection settings. [wal] is skipped for in-memory
/// databases, which cannot use it.
Database configure(Database db, {required bool wal}) {
  if (wal) db.execute('PRAGMA journal_mode = WAL');
  db
    ..execute('PRAGMA busy_timeout = ${busyTimeout.inMilliseconds}')
    ..execute('PRAGMA foreign_keys = ON');
  return db;
}

/// Runs the [migrations] steps [db] has not run yet, all in one write
/// transaction. The version is read again inside it, so two processes
/// opening an old database at once migrate it only once.
Database migrate(Database db, [List<String> migrations = schema.migrations]) {
  db.execute('BEGIN IMMEDIATE');
  try {
    final from = db.userVersion;
    if (from == 0) db.execute('PRAGMA application_id = ${schema.applicationId}');
    migrations.skip(from).forEach(db.execute);
    if (migrations.length > from) db.userVersion = migrations.length;
    db.execute('COMMIT');
  } on Object {
    db.execute('ROLLBACK');
    rethrow;
  }
  return db;
}

/// The schema version of [db], after checking it is a dmarks database (or
/// a new, empty file) this version can use.
int _checkVersion(Database db, String path, int known) {
  final version = db.userVersion;
  final ours = db.select('PRAGMA application_id').single.values.single == schema.applicationId;
  final empty = db.select('SELECT 1 FROM sqlite_schema LIMIT 1').isEmpty;
  if (!ours && !(version == 0 && empty)) throw NotADmarksDatabase(path);
  if (version > known) throw DatabaseTooNew(path, version, known);
  return version;
}

/// The SQLite library actually loaded (the bundled one, not the system's).
String get sqliteVersion => sqlite3.version.libVersion;
