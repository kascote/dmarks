import 'dart:io';

import 'package:args/command_runner.dart';

import '../app.dart';
import '../database.dart';
import '../importers/firefox.dart';
import '../importers/pinboard.dart';
import '../shared/clean.dart';
import '../shared/exit_code.dart';

const _supportedFormats = ['firefox', 'pinboard'];

/// Import bookmarks from a file
class ImportCommand extends Command<int> {
  final Context _ctx;

  /// Creates a new ImportCommand
  ImportCommand(this._ctx) {
    argParser
      ..addOption('path', abbr: 'p', help: 'file path to import bookmarks from', mandatory: true)
      ..addOption('type', abbr: 't', help: 'format to use (values: firefox | pinboard)', mandatory: true);
  }

  @override
  String get description => 'Import bookmarks from a file';

  @override
  String get name => 'import';

  // @override
  // String get usage => '${_ctx.appInfo.appName} import --path <filePath> --type <firefox>';

  @override
  Future<int> run() async {
    final options = argResults!;

    if (!options.wasParsed('path')) {
      usageException('must specify a file path (--path option)');
    }
    if (!options.wasParsed('type')) {
      usageException('must specify a parser type (--type option)');
    }

    final file = File(options['path'] as String);

    if (!file.existsSync()) {
      usageException('file not found: ${options['path']}');
    }

    if (!_supportedFormats.contains(options['type'])) {
      usageException('unsupported format: ${options['type']}');
    }

    var exitCode = ExitCode.success.value;
    final jsonString = await file.readAsString();
    final database = AppDatabase();

    try {
      switch (options['type']) {
        case 'firefox':
          await _firefoxImport(database, jsonString);
        case 'pinboard':
          await _pinboardImport(database, jsonString);
      }
    } catch (e, st) {
      stderr
        ..writeln(e)
        ..writeln(st);
      exitCode = ExitCode.error.value;
    } finally {
      await database.close();
    }

    return exitCode;
  }

  Future<void> _firefoxImport(AppDatabase database, String jsonString) async {
    final parser = FirefoxParser();

    for (final bookmark in parser.parseJson(jsonString)) {
      final sanitizedUrl = cleanUrl(uri: Uri.parse(bookmark.uri));
      final exists = await database.bookmarkExists(url: sanitizedUrl.toString());
      if (exists == null) {
        final tags = <String>[];
        if (bookmark.folder.isNotEmpty) {
          bookmark.folder.split('/').forEach(tags.add);
        }
        await database.addBookmark(
          url: sanitizedUrl.toString(),
          title: bookmark.title,
          tags: tags,
          dateAdded: DateTime.fromMicrosecondsSinceEpoch(int.parse(bookmark.dateAdded)),
        );
      }
    }
  }

  Future<void> _pinboardImport(AppDatabase database, String jsonString) async {
    final parser = PinboardParser();

    for (final bookmark in parser.parseJson(jsonString)) {
      final sanitizedUrl = cleanUrl(uri: Uri.parse(bookmark.uri));
      final exists = await database.bookmarkExists(url: sanitizedUrl.toString());
      if (exists == null) {
        final tags = <String>[];
        if (bookmark.folder.isNotEmpty) {
          bookmark.folder.split(' ').forEach(tags.add);
        }
        await database.addBookmark(
          url: sanitizedUrl.toString(),
          title: bookmark.title,
          description: bookmark.description,
          tags: tags,
          dateAdded: DateTime.parse(bookmark.dateAdded),
          toRead: bookmark.toRead == 'yes',
        );
      }
    }
  }
}
