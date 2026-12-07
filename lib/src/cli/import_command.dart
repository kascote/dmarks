import 'dart:io';

import 'package:model/model.dart';

import '../core/bookmarks.dart';
import '../db/store.dart';
import '../import/import_file.dart';
import '../import/summary.dart';
import 'db_command.dart';

class ImportCommand extends DbCommand {
  new() {
    argParser
      ..addOption(
        'format',
        abbr: 'f',
        allowed: [for (final f in ImportFormat.values) f.name],
        allowedHelp: {
          'firefox': 'Firefox JSON backup (Library › Import and Backup › Backup…)',
          'chrome': "Chrome's Bookmarks file, from the profile directory",
          'html': 'HTML export of Firefox or Chrome (Netscape bookmark file)',
          'pinboard': 'Pinboard JSON export',
        },
        help: 'Format of the file. Default: told from its content.',
      )
      ..addMultiOption(
        'tag',
        abbr: 't',
        valueHelp: 'name',
        help: 'Tag added to every imported bookmark (repeat, or separate with commas).',
      );
  }

  @override
  String get name => 'import';

  @override
  String get description =>
      'Import bookmarks from a browser export.\n\n'
      "Folders become tags (not the browser's own root folders). Importing a file again only adds what is new: "
      'missing tags, an empty title or description, an earlier date. Bookmarks in the trash are left alone; '
      'purged ones come back.';

  @override
  String get invocation => 'dmarks import <file> [options]';

  @override
  int run() {
    final args = argResults!;
    if (args.rest.length != 1) usageException('Give one file to import.');
    final path = args.rest.single;
    final tags = _tags(args.multiOption('tag'));

    final String text;
    try {
      text = decodeImportFile(File(path).readAsBytesSync());
    } on FileSystemException catch (e) {
      stderr.writeln('Cannot read $path: ${e.osError?.message ?? e.message}');
      return 1;
    }

    final format = args.option('format');
    final ImportSummary summary;
    final ImportFormat used;
    final db = openDb();
    try {
      used = format == null ? detectFormat(text) : ImportFormat.values.byName(format);
      summary = Bookmarks(Store(db)).import(parseImportFile(text, used), tags: tags);
    } on ImportFileError catch (e) {
      stderr
        ..writeln(e.message)
        ..writeln('Nothing was imported.');
      return 1;
    } finally {
      db.close();
    }
    _report(path, used, summary);
    return 0;
  }

  List<String> _tags(List<String> raw) {
    try {
      return normalizeTags(raw);
    } on InvalidTag catch (e) {
      usageException(e.message);
    }
  }
}

String _label(ImportOutcome outcome) => switch (outcome) {
  ImportOutcome.added => 'added',
  ImportOutcome.merged => 'merged',
  ImportOutcome.unchanged => 'unchanged',
  ImportOutcome.skippedDeleted => 'skipped, in the trash',
  ImportOutcome.skippedScheme => 'skipped, not http(s)',
  ImportOutcome.invalid => 'invalid',
};

void _report(String path, ImportFormat format, ImportSummary summary) {
  final width = summary.total.toString().length;
  stdout.writeln('Imported $path (${format.name}): ${summary.total} entries');
  for (final outcome in ImportOutcome.values) {
    final count = summary[outcome];
    if (count > 0 || outcome == ImportOutcome.added) {
      stdout.writeln('  ${count.toString().padLeft(width)}  ${_label(outcome)}');
    }
  }
  if (summary.invalidUrls.isNotEmpty) {
    stdout.writeln(
      summary[ImportOutcome.invalid] > summary.invalidUrls.length ? 'First invalid entries:' : 'Invalid entries:',
    );
    for (final message in summary.invalidUrls) {
      stdout.writeln('  $message');
    }
  }
  if (summary.droppedTags.isNotEmpty) {
    stdout.writeln(
      'Folder or tag names dropped (not valid tags): ${summary.droppedTags.map((t) => '"$t"').join(', ')}',
    );
  }
}
