import 'dart:io';

import 'package:args/command_runner.dart';

import '../app.dart';
import '../database.dart';
import '../shared/clean.dart';
import '../shared/exit_code.dart';

/// Update an existing bookmark URL
class UpdateCommand extends Command<int> {
  final Context _ctx;

  /// Creates a new UpdateCommand
  UpdateCommand(this._ctx) {
    argParser
      ..addOption('id', abbr: 'i', help: 'ID of the bookmark to update', mandatory: true)
      ..addOption('url', abbr: 'u', help: 'New URL for the bookmark', mandatory: true);
  }

  @override
  String get description => 'Update an existing bookmark URL';

  @override
  String get name => 'update';

  @override
  Future<int> run() async {
    final options = argResults!;

    if (!options.wasParsed('id') || !options.wasParsed('url')) {
      usageException('must specify both an ID and a URL');
    }

    final uri = Uri.tryParse(options['url'] as String);
    if (uri == null) {
      usageException('invalid URL, please verify is correct or enclose in quotes');
    }

    var exitCode = ExitCode.success.value;
    final database = AppDatabase();

    try {
      final id = int.parse(options['id'] as String);
      final newUrl = cleanUrl(uri: uri);

      final bookmark = await database.getBookmarkById(id);
      if (bookmark == null) {
        stderr.writeln('Bookmark with ID $id not found');
        exitCode = ExitCode.error.value;
      } else {
        await database.updateBookmarkUrl(id: id, url: newUrl.toString());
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
