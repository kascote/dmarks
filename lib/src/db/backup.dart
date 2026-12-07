import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// Writes a consistent copy of [db] to [file] with `VACUUM INTO`, safe while
/// other connections use it. Creates the directory; fails if [file] exists.
void backupDatabase(Database db, String file) {
  File(file).parent.createSync(recursive: true);
  db.execute('VACUUM INTO ?', [file]);
}
