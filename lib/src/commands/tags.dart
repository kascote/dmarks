import 'dart:io';

import 'package:args/command_runner.dart';

import '../app.dart';
import '../database.dart';
import '../shared/exit_code.dart';

/// List all tags
class TagsCommand extends Command<int> {
  final Context _ctx;

  /// Creates a new TagsCommand
  TagsCommand(this._ctx) {
    argParser
      ..addFlag('list', abbr: 'l', help: 'List all tags')
      ..addOption('filter', abbr: 'f', help: 'Filter tags, comma separated')
      ..addOption('count', abbr: 'c', help: 'Filter tags by bookmark count (e.g., >5, <10, =3)')
      ..addFlag('list-bookmarks', abbr: 'b', help: 'List bookmarks for each tag');
  }

  @override
  String get description => 'Tags handling';

  @override
  String get name => 'tags';

  @override
  Future<int> run() async {
    var exitCode = ExitCode.success.value;
    final options = argResults!;
    final database = AppDatabase();

    try {
      if (options['list'] as bool) {
        final tagsFilter = options['filter'] != null ? (options['filter'] as String).split(',') : null;
        final countFilter = options['count'] != null ? options['count'] as String : null;
        final listBookmarks = options['list-bookmarks'] as bool;
        await _listTags(database, tagsFilter, countFilter, listBookmarks);
      } else {
        usageException('No valid option provided');
      }
    } catch (e) {
      stderr.writeln(e);
      exitCode = ExitCode.error.value;
    } finally {
      await database.close();
    }

    return exitCode;
  }

  Future<void> _listTags(
      AppDatabase database, List<String>? tagsFilter, String? countFilter, bool listBookmarks) async {
    final tags = await database.getTags(tagList: tagsFilter, countFilter: countFilter);
    if (tags.isEmpty) {
      stdout.writeln('No tags found.');
      return;
    }

    stdout.writeln('Tags:');
    var totBookmarks = 0;
    for (final tag in tags) {
      stdout.writeln('- ${tag.$1.name} (${tag.$2})');
      totBookmarks += tag.$2;

      if (listBookmarks) {
        final bookmarks = await database.getBookmarksByTag(tag.$1.id);
        for (final bookmark in bookmarks) {
          stdout.writeln('  - Title: ${bookmark.title}');
          stdout.writeln('    URL: ${bookmark.url}');
          stdout.writeln('    Description: ${bookmark.description ?? 'No description'}');
        }
      }
    }
    stdout.writeln('Total: ${tags.length} ($totBookmarks)');
  }
}
