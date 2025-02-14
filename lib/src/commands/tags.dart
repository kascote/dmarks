import 'dart:io';

import 'package:args/command_runner.dart';

import '../database.dart';
import '../extensions/arg_results.dart';
import '../shared/exit_code.dart';

/// Tags handling
class TagsCommand extends Command<int> {
  /// Creates a new TagsCommand
  TagsCommand() {
    addSubcommand(ListTagsCommand());
    addSubcommand(AddTagCommand());
    addSubcommand(RemoveTagCommand());
  }

  @override
  String get description => 'Tags handling';

  @override
  String get name => 'tags';

  @override
  Future<int> run() async {
    printUsage();
    return ExitCode.usage.value;
  }
}

/// List all tags
class ListTagsCommand extends Command<int> {
  /// Creates a new ListTagsCommand
  ListTagsCommand() {
    argParser
      ..addOption('filter', abbr: 'f', help: 'Filter tags, comma separated')
      ..addOption('count', abbr: 'c', help: 'Filter tags by bookmark count (e.g., >5, <10, =3)')
      ..addFlag('bookmarks', abbr: 'b', help: 'List bookmarks for each tag');
  }

  @override
  String get description => 'List all tags';

  @override
  String get name => 'list';

  @override
  Future<int> run() async {
    var exitCode = ExitCode.success.value;
    final options = argResults!;
    final database = AppDatabase();

    try {
      final tagsFilter = options.getList('filter');
      final countFilter = options.getString('count');
      final listBookmarks = options.getBool('bookmarks');
      await _listTags(database, tagsFilter, countFilter, listBookmarks);
    } catch (e) {
      stderr.writeln(e);
      exitCode = ExitCode.error.value;
    } finally {
      await database.close();
    }

    return exitCode;
  }

  Future<void> _listTags(
    AppDatabase database,
    List<String> tagsFilter,
    String? countFilter,
    bool listBookmarks,
  ) async {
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
          stdout
            ..writeln('  - Title: ${bookmark.title} (id: ${bookmark.id})')
            ..writeln('    URL: ${bookmark.url}')
            ..writeln('    Description: ${bookmark.description ?? 'No description'}');
        }
      }
    }
    stdout.writeln('Total: ${tags.length} ($totBookmarks)');
  }
}

/// Add tags to a bookmark
class AddTagCommand extends Command<int> {
  /// Creates a new AddTagCommand
  AddTagCommand() {
    argParser
      ..addOption('bookmarkId', abbr: 'b', help: 'Bookmark ID', mandatory: true)
      ..addOption('tags', abbr: 't', help: 'Tags to add, comma separated', mandatory: true);
  }

  @override
  String get description => 'Add tags to a bookmark';

  @override
  String get name => 'add';

  @override
  Future<int> run() async {
    var exitCode = ExitCode.success.value;
    final options = argResults!;
    final database = AppDatabase();

    try {
      final bookmarkId = int.parse(options['bookmarkId'] as String);
      final tags = (options['tags'] as String).split(',').map((tag) => tag.trim()).toList();
      for (final tag in tags) {
        if (tag.isNotEmpty) {
          final tagId = await database.checkAddTag(tag: tag);
          await database.addBookmarkTag(bookmarkId: bookmarkId, tagId: tagId);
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

/// Remove tags from a bookmark
class RemoveTagCommand extends Command<int> {
  /// Creates a new RemoveTagCommand
  RemoveTagCommand() {
    argParser
      ..addOption('bookmarkId', abbr: 'b', help: 'Bookmark ID')
      ..addOption('tags', abbr: 't', help: 'Tags to remove, comma separated', mandatory: true);
  }

  @override
  String get description => 'Remove tags from a bookmark';

  @override
  String get name => 'remove';

  @override
  Future<int> run() async {
    var exitCode = ExitCode.success.value;
    final options = argResults!;
    final database = AppDatabase();

    try {
      final bookmarkId = options['bookmarkId'] != null ? int.parse(options['bookmarkId'] as String) : null;
      final tags = (options['tags'] as String).split(',').map((tag) => tag.trim()).toList();

      if (bookmarkId == null) {
        stdout.write('Are you sure you want to remove the tags from all bookmarks? (y/n): ');
        final confirmation = stdin.readLineSync();
        if (confirmation?.toLowerCase() != 'y') {
          stdout.writeln('Operation cancelled.');
          return ExitCode.success.value;
        }
      }

      for (final tag in tags) {
        if (tag.isNotEmpty) {
          final tagId = await database.tagExists(tag: tag);
          if (tagId != null) {
            if (bookmarkId != null) {
              await database.removeBookmarkTag(bookmarkId: bookmarkId, tagId: tagId);
            } else {
              await database.removeTagFromAllBookmarks(tagId: tagId);
            }
          }
        }
      }
    } catch (e, st) {
      stderr
        ..writeln(e)
        ..writeln(st);
      exitCode = ExitCode.error.value;
    } finally {
      await database.close();
    }

    return exitCode;
  }
}
