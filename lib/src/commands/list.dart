import 'dart:io';

import 'package:args/command_runner.dart';

import '../app.dart';
import '../database.dart';
import '../extensions/arg_results.dart';
import '../shared/exit_code.dart';

/// List Bookmarks
class ListCommand extends Command<int> {
  final Context _ctx;

  /// Creates a new ListCommand
  ListCommand(this._ctx) {
    argParser
      ..addFlag('invalid', abbr: 'v', help: 'List only invalid bookmarks', negatable: false)
      ..addFlag('deleted', abbr: 'd', help: 'List only deleted bookmarks', negatable: false)
      ..addFlag('details', abbr: 's', help: 'Include more details about the bookmarks', negatable: false)
      ..addOption('tags', abbr: 't', help: 'List bookmarks by tags (separated by semicolons)')
      ..addOption('bookmarkId', abbr: 'i', help: 'List bookmarks by bookmark ID');
  }

  @override
  String get description => 'List bookmarks';

  @override
  String get name => 'list';

  @override
  Future<int> run() async {
    final options = argResults!;
    final isInvalid = options.flag('invalid');
    final isDeleted = options.flag('deleted');
    final tags = options.getList('tags');
    final includeDetails = options.flag('details');
    final bookmarkIds = options.getListInt('bookmarkId');

    if (isDeleted && isInvalid) {
      stderr.writeln('Cannot list both invalid and deleted bookmarks.');
      return ExitCode.error.value;
    }

    final db = AppDatabase();

    try {
      List<Bookmark> bookmarks;
      if (tags.isNotEmpty) {
        bookmarks = await db.getBookmarksByTags(tags);
      } else if (bookmarkIds.isNotEmpty) {
        bookmarks = await db.getBookmarksByIds(bookmarkIds);
      } else {
        bookmarks = await db.getBookmarks(isValid: !isInvalid, isDeleted: isDeleted);
      }

      if (bookmarks.isEmpty) {
        stdout.writeln('No bookmarks found.');
      } else {
        for (final bookmark in bookmarks) {
          stdout.writeln('[${bookmark.id}] ${bookmark.title} (${bookmark.url})');
          if (includeDetails) {
            stdout
              ..writeln('  Description: ${bookmark.description ?? 'N/A'}')
              ..writeln('  Created At: ${bookmark.createdAt}')
              ..writeln('  Last Checked: ${bookmark.lastChecked ?? 'N/A'}')
              ..writeln('  Is Favorite: ${bookmark.isFavorite}')
              ..writeln('  To Read: ${bookmark.toRead}');
          }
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
