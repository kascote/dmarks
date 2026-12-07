import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:model/model.dart';

import '../core/bookmarks.dart';
import 'db_command.dart';
import 'format.dart';

class TagsCommand extends Command<int> {
  new() {
    addSubcommand(_ListTags());
    addSubcommand(_AddTags());
    addSubcommand(_RemoveTags());
    addSubcommand(_RenameTag());
    addSubcommand(_DeleteTags());
  }

  @override
  String get name => 'tags';

  @override
  String get description =>
      'List tags, tag and untag bookmarks, rename and delete tags.\n\n'
      'Tag names are lowercased, with spaces collapsed; a comma separates tags on the command line.';
}

class _ListTags extends DbCommand {
  new() {
    argParser
      ..addOption('min', valueHelp: 'n', help: 'Only tags on at least n bookmarks.')
      ..addOption('max', valueHelp: 'n', help: 'Only tags on at most n bookmarks.')
      ..addFlag('json', negatable: false, help: 'JSON: [{"name": ..., "count": n}, ...].');
  }

  @override
  String get name => 'list';

  @override
  String get description =>
      'List tags by name, with how many bookmarks have each (the trash not counted: a tag only deleted bookmarks '
      'have shows 0).';

  @override
  Future<int> run() async {
    final min = intOption('min');
    final max = intOption('max');
    final all = await withBookmarks((marks) => marks.tags());
    final tags = all.where((t) => t.count >= (min ?? 0) && t.count <= (max ?? t.count)).toList();
    if (args.flag('json')) {
      stdout.writeln(toJsonText([for (final t in tags) t.toJson()]));
      return 0;
    }
    final width = tags.fold(0, (w, t) => '${t.count}'.length > w ? '${t.count}'.length : w);
    for (final t in tags) {
      stdout.writeln('${'${t.count}'.padLeft(width)}  ${t.name}');
    }
    stdout.writeln(tags.length == 1 ? '1 tag' : '${tags.length} tags');
    return 0;
  }
}

/// `tags add|remove <id> <tag>...`
abstract class _TagBookmark extends DbCommand {
  @override
  String get invocation => 'dmarks tags $name <id> <tag>... [options]';

  Bookmark apply(Bookmarks marks, BookmarkId id, List<String> tags);

  @override
  Future<int> run() async {
    if (args.rest.length < 2) usageException('Give a bookmark id and at least one tag.');
    final id = parseId(args.rest.first);
    final tags = tagArgs(args.rest.skip(1));
    final b = await withBookmarks((marks) => apply(marks, id, tags));
    stdout.writeln(bookmarkLine(b));
    return 0;
  }
}

class _AddTags extends _TagBookmark {
  @override
  String get name => 'add';

  @override
  String get description => 'Add tags to a bookmark.';

  @override
  Bookmark apply(Bookmarks marks, BookmarkId id, List<String> tags) => marks.addTags(id, tags);
}

class _RemoveTags extends _TagBookmark {
  @override
  String get name => 'remove';

  @override
  String get description => 'Remove tags from a bookmark. A tag left on no bookmark is gone.';

  @override
  Bookmark apply(Bookmarks marks, BookmarkId id, List<String> tags) => marks.removeTags(id, tags);
}

class _RenameTag extends DbCommand {
  @override
  String get name => 'rename';

  @override
  String get description => 'Rename a tag. Renaming it to a tag that exists merges the two.';

  @override
  String get invocation => 'dmarks tags rename <from> <to> [options]';

  @override
  Future<int> run() async {
    if (args.rest.length != 2) usageException('Give the tag to rename and its new name.');
    final from = tagArg(args.rest[0]);
    final to = tagArg(args.rest[1]);
    final merged = await withBookmarks(
      (marks) => marks.transaction(() {
        final existed = marks.tags().any((t) => t.name == to);
        marks.renameTag(from, to);
        return existed && from != to;
      }),
    );
    stdout.writeln(merged ? 'Merged "$from" into "$to".' : 'Renamed "$from" to "$to".');
    return 0;
  }
}

class _DeleteTags extends DbCommand {
  @override
  String get name => 'delete';

  @override
  String get description => 'Delete tags, removing them from every bookmark.';

  @override
  String get invocation => 'dmarks tags delete <tag>... [options]';

  @override
  Future<int> run() async {
    if (args.rest.isEmpty) usageException('Give at least one tag.');
    final names = tagArgs(args.rest);
    var failed = false;
    await withBookmarks((marks) {
      for (final name in names) {
        try {
          marks.deleteTag(name);
          stdout.writeln('Deleted "$name".');
        } on TagNotFound catch (e) {
          stderr.writeln('${e.message}.');
          failed = true;
        }
      }
    });
    return failed ? 1 : 0;
  }
}
