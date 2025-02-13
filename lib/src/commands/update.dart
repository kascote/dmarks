import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:drift/drift.dart';

import '../app.dart';
import '../database.dart';
import '../extensions/arg_results.dart';
import '../shared/clean.dart';
import '../shared/exit_code.dart';

/// Update an existing bookmark URL
class UpdateCommand extends Command<int> {
  final Context _ctx;

  /// Creates a new UpdateCommand
  UpdateCommand(this._ctx) {
    argParser
      ..addOption('id', abbr: 'i', help: 'ID of the bookmark to update', mandatory: true)
      ..addOption('url', abbr: 'u', help: 'New URL for the bookmark')
      ..addFlag('toRead', abbr: 'r', help: 'Set or unset the "toRead" field');
  }

  @override
  String get description => 'Update an existing bookmark URL';

  @override
  String get name => 'update';

  @override
  Future<int> run() async {
    final options = argResults!;
    Uri? uri;

    final bmId = options.getInt('id');
    if (bmId == null) usageException('Must specify an ID');

    final url = options.getString('url');
    if (url != null) {
      uri = Uri.tryParse(url);
      if (uri == null) {
        usageException('Invalid URL, please verify it is correct or enclose in quotes');
      }
    }

    var exitCode = ExitCode.success.value;
    final database = AppDatabase();

    try {
      final id = int.parse(options['id'] as String);
      Uri? newUrl;
      if (uri != null) {
        newUrl = cleanUrl(uri: uri);
      }

      final bookmark = await database.getBookmarkById(id);
      if (bookmark == null) {
        stderr.writeln('Bookmark with ID $id not found');
        exitCode = ExitCode.error.value;
      } else {
        var bm = bookmark.copyWith();
        if (options.wasParsed('toRead')) bm = bm.copyWith(toRead: Value(options.flag('toRead')));
        if (url != null) bm = bm.copyWith(url: newUrl.toString());

        await database.updateBookmark(bookmark: bm);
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
