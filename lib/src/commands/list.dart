import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:dmarks/src/shared/exit_code.dart';

import '../app.dart';
import '../database.dart';

/// List Bookmarks
class ListCommand extends Command<int> {
  final Context _ctx;

  /// Creates a new ListCommand
  ListCommand(this._ctx) {
    argParser
      ..addOption('limit', abbr: 'l', help: 'Limit the number of bookmarks to list', defaultsTo: '10')
      ..addFlag('invalid', abbr: 'i', help: 'List only invalid bookmarks', negatable: false);
  }

  @override
  String get description => 'List bookmarks';

  @override
  String get name => 'list';

  @override
  Future<int> run() async {
    final options = argResults!;
    var limit = 10;
    var isValid = true;

    if (options.wasParsed('limit')) {
      limit = int.tryParse(options['limit']! as String) ?? 10;
      if (limit <= 0) {
        stderr.writeln('Limit must be greater than zero.');
        return ExitCode.error.value;
      }
    }

    if (options['invalid'] as bool) {
      isValid = false;
    }

    final db = AppDatabase();

    try {
      final bookmarks = await db.getBookmarks(limit: limit, isValid: isValid);

      if (bookmarks.isEmpty) {
        stdout.writeln('No bookmarks found.');
      } else {
        for (final bookmark in bookmarks) {
          stdout.writeln('Bookmark: [${bookmark.id}] ${bookmark.title} (${bookmark.url})');
        }
      }
    } catch (e) {
      stderr.writeln('Error: $e');
      return ExitCode.error.value;
    }

    return ExitCode.success.value;
  }
}
