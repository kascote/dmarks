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
    argParser.addOption('ids', abbr: 'i', help: 'Comma-separated list of bookmark IDs');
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

    try {
      final ids = options.getListInt('ids');
      for (final id in ids) {
        await database.softDeleteBookmark(bookmarkId: id);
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
