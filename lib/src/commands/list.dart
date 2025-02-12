import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:dmarks/src/shared/exit_code.dart';

import '../app.dart';
import '../database.dart';
import '../extensions/arg_results.dart';

/// List Bookmarks
class ListCommand extends Command<int> {
  final Context _ctx;

  /// Creates a new ListCommand
  ListCommand(this._ctx) {
    argParser
      ..addOption('limit', abbr: 'l', help: 'Limit the number of bookmarks to list')
      ..addFlag('invalid', abbr: 'i', help: 'List only invalid bookmarks', negatable: false)
      ..addFlag('deleted', abbr: 'd', help: 'List only deleted bookmarks', negatable: false);
  }

  @override
  String get description => 'List bookmarks';

  @override
  String get name => 'list';

  @override
  Future<int> run() async {
    final options = argResults!;
    var limit = -1;
    final isInvalid = options.flag('invalid');
    final isDeleted = options.flag('deleted');

    if (isDeleted && isInvalid) {
      stderr.writeln('Cannot list both invalid and deleted bookmarks.');
      return ExitCode.error.value;
    }

    if (options.wasParsed('limit')) {
      final tmp = options.getInt('limit');
      if (tmp == null) {
        stderr.writeln('Invalid limit value.');
        return ExitCode.error.value;
      }
      if (tmp <= 0) {
        stderr.writeln('Limit must be greater than zero.');
        return ExitCode.error.value;
      }
      limit = tmp;
    }

    final db = AppDatabase();

    try {
      final bookmarks = await db.getBookmarks(limit: limit, isValid: !isInvalid, isDeleted: isDeleted);

      if (bookmarks.isEmpty) {
        stdout.writeln('No bookmarks found.');
      } else {
        for (final bookmark in bookmarks) {
          stdout.writeln('[${bookmark.id}] ${bookmark.title} (${bookmark.url})');
        }
        stdout.writeln('Total: ${bookmarks.length}');
      }
    } catch (e) {
      stderr.writeln('Error: $e');
      return ExitCode.error.value;
    }

    return ExitCode.success.value;
  }
}
