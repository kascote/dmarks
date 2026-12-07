import 'dart:io';

import 'package:model/model.dart';

import 'db_command.dart';
import 'format.dart';

class UpdateCommand extends DbCommand {
  new() {
    argParser
      ..addOption('url', valueHelp: 'url', help: 'New URL (refused if another bookmark has it).')
      ..addOption('title', valueHelp: 'text', help: 'New title.')
      ..addOption('description', valueHelp: 'text', help: 'New description.')
      ..addFlag('to-read', abbr: 'r', help: 'Mark it to read (--no-to-read: unmark).')
      ..addFlag('favorite', abbr: 'f', help: 'Mark it favorite (--no-favorite: unmark).');
  }

  @override
  String get name => 'update';

  @override
  String get description =>
      "Change a bookmark's URL, title, description, or to-read and favorite marks.\n\n"
      'A new URL forgets the last check, which was about the old one. Tags: see `dmarks tags`.';

  @override
  String get invocation => 'dmarks update <id> [options]';

  @override
  Future<int> run() async {
    if (args.rest.length != 1) usageException('Give one bookmark id.');
    final id = parseId(args.rest.single);
    final patch = BookmarkPatch(
      url: args.option('url'),
      title: args.option('title'),
      description: args.option('description'),
      toRead: flagFilter('to-read'),
      favorite: flagFilter('favorite'),
    );
    if ([patch.url, patch.title, patch.description, patch.toRead, patch.favorite].every((v) => v == null)) {
      usageException('Nothing to change: give --url, --title, --description, --to-read or --favorite.');
    }
    final b = await withBookmarks((marks) => marks.update(id, patch));
    stdout.writeln(bookmarkDetails(b));
    return 0;
  }
}
