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
    argParser.addOption(
      'limit',
      abbr: 'l',
      help: 'Limit the number of bookmarks to list',
      defaultsTo: '10',
    );
  }

  @override
  String get description => 'List bookmarks';

  @override
  String get name => 'list';

  @override
  Future<int> run() async {
    final options = argResults!;
    var limit = 10;

    if (options.wasParsed('limit')) {
      limit = int.tryParse(options['limit']! as String) ?? 10;
      if (limit <= 0) {
        stderr.writeln('Limit must be greater than zero.');
        return ExitCode.error.value;
      }
    }

    final db = AppDatabase();

    try {
      final bookmarks = await (db.select(db.bookmarks)..limit(limit)).get();

      if (bookmarks.isEmpty) {
        stdout.writeln('No bookmarks found.');
      } else {
        for (final bookmark in bookmarks) {
          stdout.writeln('Bookmark: ${bookmark.title} (${bookmark.url})');
        }
      }
    } catch (e) {
      stderr.writeln('Error: $e');
      return ExitCode.error.value;
    }

    return ExitCode.success.value;
  }
}
