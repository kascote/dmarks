import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// How long a connection waits for another one's write lock before failing
/// with `SQLITE_BUSY`.
const busyTimeout = Duration(seconds: 5);

/// Opens (creating it and its directory if needed) the database at [path].
///
/// WAL mode and a busy timeout let the CLI read and write while `serve` holds
/// the same file open; foreign keys are on for every connection.
Database openDatabase(String path) {
  File(path).parent.createSync(recursive: true);
  final db = sqlite3.open(path);
  try {
    configure(db, wal: true);
  } on Object {
    db.close();
    rethrow;
  }
  return db;
}

/// Opens an in-memory database configured like [openDatabase], for tests.
Database openMemoryDatabase() => configure(sqlite3.openInMemory(), wal: false);

/// Applies the per-connection settings. [wal] is skipped for in-memory
/// databases, which cannot use it.
Database configure(Database db, {required bool wal}) {
  if (wal) db.execute('PRAGMA journal_mode = WAL');
  db
    ..execute('PRAGMA busy_timeout = ${busyTimeout.inMilliseconds}')
    ..execute('PRAGMA foreign_keys = ON');
  return db;
}

/// The SQLite library actually loaded (the bundled one, not the system's).
String get sqliteVersion => sqlite3.version.libVersion;
