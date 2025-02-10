import 'dart:io';

import 'package:args/command_runner.dart';

import '../app.dart';
import '../database.dart';
import '../shared/exit_code.dart';

/// Bookmark handling
class BookmarkCommand extends Command<int> {
  final Context _ctx;

  /// Creates a new BookmarkCommand
  BookmarkCommand(this._ctx) {
    addSubcommand(DeleteBookmarkCommand(_ctx));
  }

  @override
  String get description => 'Bookmark handling';

  @override
  String get name => 'bookmark';

  @override
  Future<int> run() async {
    printUsage();
    return ExitCode.usage.value;
  }
}

/// Delete bookmarks by IDs
class DeleteBookmarkCommand extends Command<int> {
  final Context _ctx;

  /// Creates a new DeleteBookmarkCommand
  DeleteBookmarkCommand(this._ctx) {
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
      final ids = (options['ids'] as String).split(',').map((id) => int.parse(id.trim())).toList();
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
