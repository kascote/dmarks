import 'dart:async';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:model/model.dart';
import 'package:sqlite3/sqlite3.dart';

import '../core/bookmarks.dart';
import '../db/database.dart';
import '../db/store.dart';
import '../paths.dart';

/// A command that works on the database: adds `--db` and opens it.
abstract class DbCommand extends Command<int> {
  new() {
    argParser.addOption(
      'db',
      valueHelp: 'file',
      help: 'Database file. Default: \$${DmarksPaths.databaseEnvVar}, else ${DmarksPaths.defaultDatabaseHelp}.',
    );
  }

  ArgResults get args => argResults!;

  /// Where dmarks's files are, from the environment.
  DmarksPaths get paths => DmarksPaths.fromEnvironment();

  /// The resolved database path: `--db` > `$DMARKS_DB` > default.
  String get dbPath => paths.database(flag: args.option('db'));

  /// Opens the database at [dbPath]; the caller closes it.
  Database openDb() => openDatabase(dbPath);

  /// Runs [body] with the database open, and closes it after.
  Future<R> withBookmarks<R>(FutureOr<R> Function(Bookmarks marks) body) async {
    final db = openDb();
    try {
      return await body(Bookmarks(Store(db)));
    } finally {
      db.close();
    }
  }

  /// The bookmark ids among the positional arguments; at least one.
  List<BookmarkId> idArgs() {
    if (args.rest.isEmpty) usageException('Give at least one bookmark id.');
    return [for (final text in args.rest) parseId(text)];
  }

  BookmarkId parseId(String text) {
    final id = int.tryParse(text);
    if (id == null || id < 1) usageException('Not a bookmark id: "$text".');
    return BookmarkId(id);
  }

  /// The value of the integer option [name], if given, checked against
  /// [min] and [max].
  int? intOption(String name, {int min = 0, int? max}) {
    final text = args.option(name);
    if (text == null) return null;
    final value = int.tryParse(text);
    if (value == null || value < min || (max != null && value > max)) {
      usageException('--$name must be a number from $min${max == null ? ' up' : ' to $max'}.');
    }
    return value;
  }

  /// A negatable flag as a filter: `true` (`--x`), `false` (`--no-x`) or,
  /// when not given, `null`.
  bool? flagFilter(String name) => args.wasParsed(name) ? args.flag(name) : null;

  /// One tag name, normalized.
  String tagArg(String input) {
    try {
      return normalizeTag(input);
    } on InvalidTag catch (e) {
      usageException(e.message);
    }
  }

  /// Tag names from [inputs], each of which may hold several separated by
  /// commas, normalized.
  List<String> tagArgs(Iterable<String> inputs) {
    try {
      return normalizeTags([for (final input in inputs) ...input.split(',')]);
    } on InvalidTag catch (e) {
      usageException(e.message);
    }
  }
}
