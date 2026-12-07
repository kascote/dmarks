import 'dart:io';

import 'package:model/model.dart';

import '../core/bookmarks.dart';
import '../core/check.dart';
import '../core/validator.dart';
import '../fetch/fetch.dart';
import 'db_command.dart';

class ValidateCommand extends DbCommand {
  new() {
    argParser
      ..addFlag(
        'all',
        abbr: 'a',
        negatable: false,
        help: 'Every bookmark, however recently checked, with no limit unless --limit.',
      )
      ..addMultiOption('tag', abbr: 't', valueHelp: 'name', help: 'Only bookmarks with this tag (repeat, or commas).')
      ..addFlag('invalid', negatable: false, help: 'Only bookmarks marked invalid, however recently checked.')
      ..addOption('limit', abbr: 'n', valueHelp: 'n', help: 'Check at most n (default $defaultCheckLimit).')
      ..addFlag(
        'apply-redirects',
        negatable: false,
        help: 'Move each bookmark that permanently redirects to its new URL, instead of only suggesting it.',
      )
      ..addFlag('verbose', abbr: 'v', negatable: false, help: 'One line per bookmark checked.');
  }

  @override
  String get name => 'validate';

  @override
  String get description =>
      'Check that bookmarks still work.\n\n'
      'By default checks the bookmarks not checked in ${checkInterval.inDays} days, longest unchecked first, at '
      'most $defaultCheckLimit; with ids, exactly those. $checkWidth checks run at once, one per site.\n\n'
      'A 404 or 410 marks a bookmark invalid at once; no answer (DNS, connection, timeout) or a 5xx does after '
      '${LinkCheck.failuresToInvalid} checks in a row; a 2xx makes it valid again. 401, 403 and 429 (bot '
      'protection) count for nothing. An empty title or description is filled from the page; nothing is '
      'overwritten. An http URL that moves to the same https one is updated; other permanent redirects are only '
      'suggested, unless --apply-redirects. If every check of the first batch fails to reach its site, the '
      'network looks down: the run stops and records nothing.';

  @override
  String get invocation => 'dmarks validate [<id>...] [options]';

  @override
  Future<int> run() async {
    final verbose = args.flag('verbose');
    final fetcher = PageFetcher();
    try {
      return await withBookmarks((marks) async {
        final bookmarks = _select(marks);
        if (bookmarks.isEmpty) {
          stdout.writeln(_nothingToCheck());
          return 0;
        }
        final progress = _Progress(bookmarks.length, enabled: !verbose && stderr.hasTerminal);
        final summary = await Validator(marks, fetcher.fetch).run(
          bookmarks,
          applyRedirects: args.flag('apply-redirects'),
          onCheck: (report) => verbose ? stdout.writeln(_line(report)) : progress.tick(),
        );
        progress.clear();
        if (summary.networkDown) {
          stderr.writeln(
            'Every check of the first batch failed to reach its site: the network looks down. Nothing was recorded.',
          );
          return 1;
        }
        _report(summary);
        return 0;
      });
    } finally {
      fetcher.close();
    }
  }

  List<Bookmark> _select(Bookmarks marks) {
    final all = args.flag('all');
    final invalid = args.flag('invalid');
    final limit = intOption('limit', min: 1);
    final tags = tagArgs(args.multiOption('tag'));
    if (args.rest.isNotEmpty) {
      if (all || invalid || limit != null || tags.isNotEmpty) {
        usageException('Give bookmark ids or --all, --tag, --invalid, --limit; not both.');
      }
      return _byIds(marks);
    }
    final recent = all || invalid ? null : DateTime.now().subtract(checkInterval);
    return marks.toCheck(
      tags: tags,
      invalidOnly: invalid,
      checkedBefore: recent,
      limit: limit ?? (all ? null : defaultCheckLimit),
    );
  }

  /// The bookmarks named on the command line; those in the trash are never
  /// checked.
  List<Bookmark> _byIds(Bookmarks marks) {
    final found = <Bookmark>[];
    for (final id in {...idArgs()}) {
      final b = marks.get(id);
      if (b.isDeleted) {
        stderr.writeln('Skipped ${id.value}: in the trash.');
      } else {
        found.add(b);
      }
    }
    return found;
  }

  String _nothingToCheck() {
    if (args.rest.isNotEmpty) return 'Nothing to check.';
    if (args.flag('all') || args.flag('invalid')) return 'No bookmarks to check.';
    return 'Nothing to check: every bookmark was checked in the last ${checkInterval.inDays} days '
        '(--all checks them anyway).';
  }
}

/// `ok   12  https://example.com/  200; redirects to https://example.org/`
String _line(CheckReport r) {
  final c = r.check;
  final notes = [
    c.error ?? '${c.status}',
    if (r.merged) 'merged into ${r.after.id.value}, ${r.after.url}' else if (r.moved) 'moved to ${r.after.url}',
    if (r.after.redirectUrl != null && c.redirect != null) 'redirects to ${c.redirect}',
    if (r.refused case final url?) 'not moved to $url: in the trash',
    if (r.nowInvalid) 'now invalid',
    if (r.revived) 'valid again',
    if (c.outcome == CheckOutcome.failing && !r.after.isInvalid) '${r.after.checkFailures} in a row',
  ];
  return '${c.outcome.name.padRight(7)}  ${r.before.id.value}  ${r.before.url}  ${notes.join('; ')}';
}

void _report(ValidateSummary s) {
  final width = '${s.checked}'.length;
  String row(int n, String label) => '  ${'$n'.padLeft(width)}  $label';
  stdout
    ..writeln('Checked ${s.checked} bookmark${s.checked == 1 ? '' : 's'}:')
    ..writeln(row(s[CheckOutcome.ok], 'ok'))
    ..writeln(row(s[CheckOutcome.dead], 'dead (404, 410)'))
    ..writeln(row(s[CheckOutcome.failing], 'failing (no answer, 5xx)'))
    ..writeln(row(s[CheckOutcome.unknown], 'unknown (401, 403, 429…: not counted)'));
  final changes = [
    if (s.nowInvalid > 0) '${s.nowInvalid} now invalid',
    if (s.revived > 0) '${s.revived} valid again',
    if (s.moved > 0) '${s.moved} moved to a new URL',
    if (s.merged > 0) '${s.merged} of them merged into the bookmark that had it',
  ];
  if (changes.isNotEmpty) stdout.writeln('${changes.join(', ')}.');
  if (s.suggested > 0) {
    stdout.writeln(
      '${s.suggested} permanently redirect${s.suggested == 1 ? 's' : ''}: '
      'dmarks validate --apply-redirects <id>... moves them (see --verbose or dmarks show).',
    );
  }
  for (final r in s.refused) {
    stdout.writeln('Not moved: ${r.before.id.value} to ${r.refused}, which is in the trash.');
  }
}

/// `Checked 37/200` on the terminal while a run goes, when nothing else is
/// printed.
final class _Progress {
  new(this.total, {required this.enabled});

  final int total;
  final bool enabled;
  int _done = 0;

  void tick() {
    _done++;
    if (enabled) stderr.write('\rChecked $_done/$total');
  }

  void clear() {
    if (enabled && _done > 0) stderr.write('\r\x1b[K');
  }
}
