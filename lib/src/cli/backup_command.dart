import 'dart:io';

import '../db/backup.dart';
import 'db_command.dart';

class BackupCommand extends DbCommand {
  @override
  String get name => 'backup';

  @override
  String get description =>
      'Copy the database to a file, consistently, even while `dmarks serve` uses it.\n\n'
      'Default file: backups/<name>-<UTC time>.db next to the database (~/.dmarks/backups/ by default). An '
      'existing file is never overwritten.';

  @override
  String get invocation => 'dmarks backup [<file>] [options]';

  @override
  int run() {
    if (args.rest.length > 1) usageException('Give at most one file.');
    final source = dbPath;
    final target = File(args.rest.firstOrNull ?? backupPath(source, DateTime.now())).absolute.path;
    if (FileSystemEntity.typeSync(target) != FileSystemEntityType.notFound) {
      stderr.writeln('$target exists: give another file.');
      return 1;
    }
    final db = openDb();
    try {
      backupDatabase(db, target);
    } finally {
      db.close();
    }
    stdout.writeln('Backed up $source to $target (${_size(File(target).lengthSync())}).');
    return 0;
  }
}

String _size(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).toStringAsFixed(1)} KB'
    : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
