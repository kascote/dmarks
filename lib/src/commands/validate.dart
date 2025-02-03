import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:dmarks/src/shared/exit_code.dart';
import 'package:drift/drift.dart';

import '../app.dart';
import '../database.dart';
import '../extensions/datetime.dart';
import '../shared/clean.dart';
import '../shared/fetch_webpage.dart';

/// Validates the bookmarks file.
class ValidateCommand extends Command<int> {
  final Context _ctx;

  /// Creates a new ValidateCommand
  ValidateCommand(this._ctx) {
    argParser
      ..addOption('since', abbr: 's', help: 'Validate bookmarks that last checked since this date')
      ..addOption('tags', abbr: 't', help: 'Validate bookmarks with this tags, comma separated, only need to have one')
      ..addOption('bail', abbr: 'b', help: 'Stop on the first error')
      ..addOption('interactive', abbr: 'i', help: 'Ask each time need to update a bookmark');
  }

  @override
  String get description => 'Validate that bookmark urls are still valid';

  @override
  String get name => 'validate';

  @override
  Future<int> run() async {
    final options = argResults!;
    final database = AppDatabase();
    var exitCode = ExitCode.success.value;

    try {
      await for (final batch in database.getBookmarksInBatch(batchLimit: 1)) {
        for (final bookmark in batch) {
          print('Bookmark: ${bookmark.id} ${bookmark.url}');
          await _processBookmark(database, bookmark);
        }
      }
    } catch (error, st) {
      stderr
        ..writeln(error)
        ..writeln(st);

      exitCode = ExitCode.error.value;
    } finally {
      await database.close();
    }

    return exitCode;
  }

  Future<void> _processBookmark(AppDatabase database, Bookmark bm) async {
    try {
      final meta = await fetchWebpage(
        uri: cleanUrl(uri: Uri.parse(bm.url)),
        userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:134.0) Gecko/20100101 Firefox/134.0',
      );
      Uri? finalUrl;
      if (meta.finalUrl != null) {
        finalUrl = cleanUrl(uri: meta.finalUrl!);
      }

      await database.updateBookmark(
        bookmark: bm.copyWith(
          url: finalUrl?.toString() ?? meta.url.toString(),
          title: meta.title,
          description: Value(meta.description),
          lastChecked: Value(DateTime.now().beginningOfDate().toIso8601String()),
        ),
      );
    } on WebpageMetadataException catch (e) {
      stderr.writeln('Error procesing ${bm.url}: ${e.message}');
      await database.updateBookmark(
        bookmark: bm.copyWith(
          isValid: const Value(false),
          lastChecked: Value(DateTime.now().beginningOfDate().toIso8601String()),
        ),
      );
    }
  }
}
