import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:dmarks/src/shared/exit_code.dart';
import 'package:drift/drift.dart';

import '../app.dart';
import '../config.dart';
import '../database.dart';
import '../extensions/arg_results.dart';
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
      ..addOption('bail', abbr: 'b', help: 'Stop on the first error', defaultsTo: 'false')
      ..addOption('batch', abbr: 'a', help: 'how many bookmarks to process at a time', defaultsTo: '10')
      ..addOption('batchLimit', abbr: 'l', help: 'how iterations to process (batch * batchLimit)', defaultsTo: '10')
      ..addFlag('invalid', abbr: 'n', help: 'Validate only invalid bookmarks', negatable: false);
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
    final batch = options.getInt('batch', defaultValue: Config().batchSize)!;
    final batchLimit = options.getInt('batchLimit', defaultValue: Config().batchLimit)!;
    final bail = options.getBool('bail');
    final tags = options.getList('tags');
    DateTime? lastCheckedSince;
    if (options.wasParsed('since')) lastCheckedSince = DateTime.tryParse(options['since']! as String);
    final onlyInvalids = options.flag('invalid');

    try {
      await for (final batch in database.getBookmarksInBatch(
        batch: batch,
        batchLimit: batchLimit,
        tagList: tags,
        lastCheckedSince: lastCheckedSince,
        onlyInvalids: onlyInvalids,
      )) {
        final futures = <Future<bool>>[];
        for (final bookmark in batch) {
          stdout.writeln('Bookmark: ${bookmark.id} ${bookmark.url}');
          futures.add(_processBookmark(database, bookmark));
        }
        final result = await Future.wait(futures);
        if (bail && result.any((r) => r == false)) {
          exitCode = ExitCode.error.value;
          break;
        }
      }
    } catch (error, st) {
      stderr
        ..writeln(error)
        ..writeln(st);

      if (bail) {
        exitCode = ExitCode.error.value;
      }
    } finally {
      await database.close();
    }

    return exitCode;
  }

  Future<bool> _processBookmark(AppDatabase database, Bookmark bm) async {
    try {
      final meta = await fetchWebpage(
        uri: cleanUrl(uri: Uri.parse(bm.url)),
        userAgent: _ctx.config.userAgent,
        timeoutSeconds: _ctx.config.requestTimeout.inSeconds,
        maxRedirects: _ctx.config.maxRedirects,
        headers: _ctx.config.defaultHeaders,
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
      return true;
    } catch (e) {
      stderr.writeln('Error ${bm.url}: $e');
      await database.updateBookmark(
        bookmark: bm.copyWith(
          isValid: const Value(false),
          lastChecked: Value(DateTime.now().beginningOfDate().toIso8601String()),
        ),
      );
      return false;
    }
  }
}
