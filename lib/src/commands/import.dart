import 'dart:io';

import 'package:args/command_runner.dart';

import '../app.dart';
import '../database.dart';
import '../importers/firefox.dart';
import '../importers/html.dart';
import '../importers/pinboard.dart';
import '../shared/clean.dart';
import '../shared/exit_code.dart';

const _supportedFormats = ['firefox', 'pinboard', 'html'];

/// Import bookmarks from a file
class ImportCommand extends Command<int> {
  final Context _ctx;

  /// Creates a new ImportCommand
  ImportCommand(this._ctx) {
    argParser
      ..addOption('path', abbr: 'p', help: 'File path to import bookmarks from', mandatory: true)
      ..addOption('format', abbr: 'f', help: 'Format to use (values: firefox | pinboard | html)', mandatory: true)
      ..addOption('tag', abbr: 't', help: 'Tag to add to all imported bookmarks (default: current date)');
  }

  @override
  String get description => 'Import bookmarks from a file';

  @override
  String get name => 'import';

  @override
  Future<int> run() async {
    final options = argResults!;

    if (!options.wasParsed('path')) {
      usageException('Must specify a file path to the bookmarks file to import');
    }
    if (!options.wasParsed('format')) {
      usageException('Must specify a parser format to use');
    }

    final file = File(options['path'] as String);

    if (!file.existsSync()) {
      usageException('File not found: ${options['path']}');
    }

    if (!_supportedFormats.contains(options['format'])) {
      usageException('Unsupported format: ${options['format']}, valid options are: ${_supportedFormats.join(', ')}');
    }

    var exitCode = ExitCode.success.value;
    final content = await file.readAsString();
    final database = AppDatabase();
    final tagOption = options['tag'] as String?;
    final tag = tagOption?.isNotEmpty ?? true ? tagOption : DateTime.now().toIso8601String().split('T').first;

    try {
      switch (options['format']) {
        case 'firefox':
          await _firefoxImport(database, content, tag);
        case 'pinboard':
          await _pinboardImport(database, content, tag);
        case 'html':
          print('html');
          await _htmlImport(database, content, tag);
        default:
          stderr.writeln('Unsupported format: ${options['format']}');
          exitCode = ExitCode.usage.value;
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

  Future<void> _firefoxImport(AppDatabase database, String jsonString, String? tag) async {
    final parser = FirefoxParser();

    for (final bookmark in parser.parseJson(jsonString)) {
      final sanitizedUrl = cleanUrl(uri: Uri.parse(bookmark.uri));
      final exists = await database.bookmarkExists(url: sanitizedUrl.toString());
      if (exists == null) {
        final tags = <String>[];
        if (bookmark.folder.isNotEmpty) {
          bookmark.folder.split('/').forEach(tags.add);
        }
        if (tag != null) {
          tags.add(tag);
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

  Future<void> _pinboardImport(AppDatabase database, String jsonString, String? tag) async {
    final parser = PinboardParser();

    for (final bookmark in parser.parseJson(jsonString)) {
      final sanitizedUrl = cleanUrl(uri: Uri.parse(bookmark.uri));
      final exists = await database.bookmarkExists(url: sanitizedUrl.toString());
      if (exists == null) {
        final tags = <String>[];
        if (bookmark.folder.isNotEmpty) {
          bookmark.folder.split(' ').forEach(tags.add);
        }
        if (tag != null) {
          tags.add(tag);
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

  Future<void> _htmlImport(AppDatabase database, String htmlString, String? tag) async {
    final parser = HtmlParser();

    for (final bookmark in parser.parseHtml(htmlString)) {
      final sanitizedUrl = cleanUrl(uri: Uri.parse(bookmark.uri));
      final exists = await database.bookmarkExists(url: sanitizedUrl.toString());
      print(exists);
      if (exists == null) {
        final tags = <String>[];
        if (bookmark.folder.isNotEmpty) {
          bookmark.folder.split('/').forEach(tags.add);
        }
        if (tag != null) {
          tags.add(tag);
        }
        print('add');
        await database.addBookmark(
          url: sanitizedUrl.toString(),
          title: bookmark.title,
          tags: tags,
          dateAdded: DateTime.fromMicrosecondsSinceEpoch(int.parse(bookmark.dateAdded)),
        );
      }
    }
  }
}
