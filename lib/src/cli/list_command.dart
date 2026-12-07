import 'dart:io';

import 'package:model/model.dart';

import 'db_command.dart';
import 'format.dart';

class ListCommand extends DbCommand {
  new() {
    argParser
      ..addMultiOption(
        'tag',
        abbr: 't',
        valueHelp: 'name',
        help: 'Only with this tag (repeat, or separate with commas).',
      )
      ..addFlag('all-tags', negatable: false, help: 'With every --tag given, not any of them.')
      ..addOption(
        'state',
        abbr: 's',
        allowed: [for (final s in BookmarkState.values) s.name],
        defaultsTo: BookmarkState.active.name,
        allowedHelp: {'active': 'not in the trash', 'deleted': 'in the trash', 'all': 'both'},
        help: 'Which bookmarks.',
      )
      ..addFlag('invalid', help: 'Only those validation found dead (--no-invalid: only valid ones).')
      ..addFlag('to-read', abbr: 'r', help: 'Only those to read (--no-to-read: the others).')
      ..addFlag('favorite', abbr: 'f', help: 'Only favorites (--no-favorite: the others).')
      ..addOption(
        'sort',
        allowed: [for (final s in BookmarkSort.values) s.name],
        allowedHelp: {
          'created': 'newest first',
          'updated': 'last changed first',
          'title': 'A to Z',
          'relevance': 'best match for the words first (title, then tags, then URL and description)',
        },
        help: 'Order (default: relevance when words are given, created otherwise).',
      )
      ..addOption(
        'limit',
        abbr: 'n',
        defaultsTo: '${BookmarkQuery.defaultLimit}',
        help: 'How many to show (at most ${BookmarkQuery.maxLimit}).',
      )
      ..addOption('offset', defaultsTo: '0', help: 'How many to skip.')
      ..addFlag('details', abbr: 'd', negatable: false, help: 'Every field of each bookmark.')
      ..addFlag('json', negatable: false, help: 'JSON: {"items": [...], "total": n}.');
  }

  @override
  String get name => 'list';

  @override
  String get description =>
      'List bookmarks, or search them.\n\n'
      'Words given must each appear in the title, URL, description or a tag (case-insensitive); '
      'the best matches come first.';

  @override
  String get invocation => 'dmarks list [words...] [options]';

  @override
  Future<int> run() async {
    final text = args.rest.join(' ');
    final sort = args.option('sort');
    final query = BookmarkQuery(
      text: text,
      tags: tagArgs(args.multiOption('tag')),
      tagMatch: args.flag('all-tags') ? TagMatch.all : TagMatch.any,
      state: BookmarkState.values.byName(args.option('state')!),
      invalid: flagFilter('invalid'),
      toRead: flagFilter('to-read'),
      favorite: flagFilter('favorite'),
      sort: sort != null
          ? BookmarkSort.values.byName(sort)
          : text.trim().isEmpty
          ? BookmarkSort.created
          : BookmarkSort.relevance,
      limit: intOption('limit', min: 1, max: BookmarkQuery.maxLimit)!,
      offset: intOption('offset')!,
    );
    final page = await withBookmarks((marks) => marks.query(query));
    if (args.flag('json')) {
      stdout.writeln(toJsonText(page.toJson((b) => b.toJson())));
    } else {
      _print(page, query, details: args.flag('details'));
    }
    return 0;
  }
}

void _print(Page<Bookmark> page, BookmarkQuery query, {required bool details}) {
  if (page.total == 0) {
    stdout.writeln('No bookmarks.');
    return;
  }
  final idWidth = page.items.fold(0, (w, b) => '${b.id.value}'.length > w ? '${b.id.value}'.length : w);
  for (final b in page.items) {
    stdout.writeln(details ? '${bookmarkDetails(b)}\n' : bookmarkLine(b, idWidth: idWidth));
  }
  final first = query.offset + 1;
  final last = query.offset + page.items.length;
  final more = last < page.total ? ' (next: --offset $last)' : '';
  stdout.writeln(
    page.items.isEmpty
        ? '${page.total} in all; none past --offset ${query.offset}.'
        : '$first–$last of ${page.total}$more',
  );
}

class ShowCommand extends DbCommand {
  new() {
    argParser.addFlag('json', negatable: false, help: 'JSON, as `list --json` gives each bookmark.');
  }

  @override
  String get name => 'show';

  @override
  String get description => 'Show every field of a bookmark.';

  @override
  String get invocation => 'dmarks show <id> [options]';

  @override
  Future<int> run() async {
    if (args.rest.length != 1) usageException('Give one bookmark id.');
    final id = parseId(args.rest.single);
    final b = await withBookmarks((marks) => marks.get(id));
    stdout.writeln(args.flag('json') ? toJsonText(b.toJson()) : bookmarkDetails(b));
    return 0;
  }
}
