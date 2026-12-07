import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// Writes a consistent copy of [db] to [file] with `VACUUM INTO`, safe while
/// other connections use it. Creates the directory; fails if [file] exists.
void backupDatabase(Database db, String file) {
  File(file).parent.createSync(recursive: true);
  db.execute('VACUUM INTO ?', [file]);
}

/// Where the copy taken before migrating [dbPath] from schema [version]
/// goes: `backups/<name>-v<version>-<UTC timestamp>.db` next to it.
String migrationBackupPath(String dbPath, int version, DateTime now) => _backupPath(dbPath, '-v$version', now);

/// Where `dmarks backup` writes by default, next to [dbPath]:
/// `backups/<name>-<UTC timestamp>.db`.
String backupPath(String dbPath, DateTime now) => _backupPath(dbPath, '', now);

String _backupPath(String dbPath, String infix, DateTime now) {
  final file = File(dbPath);
  final name = file.uri.pathSegments.last;
  final stem = name.endsWith('.db') ? name.substring(0, name.length - 3) : name;
  return [file.parent.path, 'backups', '$stem$infix-${timestamp(now)}.db'].join(Platform.pathSeparator);
}

/// `20261207T103000Z`: UTC, sortable, safe in a file name.
String timestamp(DateTime time) {
  final t = time.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}${two(t.month)}${two(t.day)}T${two(t.hour)}${two(t.minute)}${two(t.second)}Z';
}
