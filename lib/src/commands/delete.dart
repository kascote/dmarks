import 'dart:io';

import 'package:args/command_runner.dart';

import '../app.dart';
import '../database.dart';
import '../extensions/arg_results.dart';
import '../shared/exit_code.dart';

/// Delete bookmarks by IDs
class DeleteCommand extends Command<int> {
  final Context _ctx;

  /// Creates a new DeleteBookmarkCommand
  DeleteCommand(this._ctx) {
    argParser
      ..addOption('ids', abbr: 'i', help: 'Comma-separated list of bookmark IDs', mandatory: true)
      ..addFlag('force', abbr: 'f', help: 'Force delete bookmarks that are already soft deleted', negatable: false)
      ..addFlag('restore', abbr: 'r', help: 'Restore bookmarks that are deleted', negatable: false);
  }

  @override
  String get description => 'Delete bookmarks by IDs';

  @override
  String get name => 'delete';

  @override
  Future<int> run() async {
    var exitCode = ExitCode.success.value;
    final options = argResults!;
    final database = AppDatabase();
    final forceDelete = options.flag('force');
    final restore = options.flag('restore');

    try {
      final ids = options.getListInt('ids');
      for (final id in ids) {
        if (restore) {
          await database.restoreBookmark(bookmarkId: id);
        } else {
          await database.softDeleteBookmark(bookmarkId: id, forceDelete: forceDelete);
        }
      }
    } catch (e) {
      stderr.writeln(e);
      exitCode = ExitCode.error.value;
    } finally {
      await database.close();
    }

    return exitCode;
  }
}
