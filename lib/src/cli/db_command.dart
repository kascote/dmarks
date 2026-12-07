import 'package:args/command_runner.dart';
import 'package:sqlite3/sqlite3.dart';

import '../db/database.dart';
import '../db/paths.dart';

/// A command that works on the database: adds `--db` and opens it.
abstract class DbCommand extends Command<int> {
  new() {
    argParser.addOption(
      'db',
      valueHelp: 'file',
      help: 'Database file. Default: \$$dbEnvVar, else ~/.dmarks/dmarks.db.',
    );
  }

  /// The resolved database path: `--db` > `$DMARKS_DB` > default.
  String get dbPath => resolveDbPath(flag: argResults?.option('db'));

  /// Opens the database at [dbPath]; the caller closes it.
  Database openDb() => openDatabase(dbPath);
}
