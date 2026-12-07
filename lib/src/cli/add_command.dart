import 'dart:io';

import 'package:model/model.dart';

import '../core/add.dart';
import '../core/check.dart';
import '../fetch/fetch.dart';
import 'db_command.dart';
import 'format.dart';

class AddCommand extends DbCommand {
  new() {
    argParser
      ..addMultiOption('tag', abbr: 't', valueHelp: 'name', help: 'Tag (repeat, or separate with commas).')
      ..addOption('title', valueHelp: 'text', help: "Title. Default: the page's.")
      ..addOption('description', valueHelp: 'text', help: "Description. Default: the page's.")
      ..addFlag('to-read', abbr: 'r', negatable: false, help: 'Mark it to read.')
      ..addFlag('favorite', abbr: 'f', negatable: false, help: 'Mark it favorite.')
      ..addFlag('fetch', defaultsTo: true, help: 'Fetch the page for its title and description, and check it.');
  }

  @override
  String get name => 'add';

  @override
  String get description =>
      'Add a bookmark.\n\n'
      'The page is fetched for its title and description, and that counts as its first check: an http URL that '
      'moves to https is stored as https, a permanent redirect is kept as a suggestion, a dead page is added but '
      'marked invalid. A URL already bookmarked is shown instead.';

  @override
  String get invocation => 'dmarks add <url> [options]';

  @override
  Future<int> run() async {
    if (args.rest.length != 1) usageException('Give one URL to add.');
    final draft = NewBookmark(
      url: args.rest.single,
      title: args.option('title') ?? '',
      description: args.option('description') ?? '',
      tags: tagArgs(args.multiOption('tag')),
      toRead: args.flag('to-read'),
      favorite: args.flag('favorite'),
    );
    final fetcher = args.flag('fetch') ? PageFetcher() : null;
    try {
      final result = await withBookmarks((marks) => addBookmark(marks, draft, fetch: fetcher?.fetch));
      _report(result);
    } finally {
      fetcher?.close();
    }
    return 0;
  }
}

void _report(AddResult result) {
  final b = result.bookmark;
  if (result.existed) {
    if (result.check?.upgrade case final https?) stdout.writeln('The URL moves to $https.');
    stdout
      ..writeln('Already bookmarked:')
      ..writeln(bookmarkDetails(b));
    if (b.isDeleted) stdout.writeln('It is in the trash: dmarks restore ${b.id.value} brings it back.');
    return;
  }
  stdout
    ..writeln('Added:')
    ..writeln(bookmarkDetails(b));
  final check = result.check;
  if (check != null) _reportCheck(b, check);
}

void _reportCheck(Bookmark b, LinkCheck check) {
  final answer = check.error ?? 'the page answered ${check.status}';
  switch (check.outcome) {
    case CheckOutcome.ok:
      if (b.redirectUrl case final url?) {
        stdout.writeln('It redirects permanently to $url: dmarks validate --apply-redirects ${b.id.value} moves it.');
      }
    case CheckOutcome.dead:
      stderr.writeln('Warning: $answer; the bookmark is marked invalid.');
    case CheckOutcome.failing:
      stderr.writeln('Warning: could not fetch the page ($answer).');
    case CheckOutcome.unknown:
      stderr.writeln('Note: $answer, so its title was not read.');
  }
}
