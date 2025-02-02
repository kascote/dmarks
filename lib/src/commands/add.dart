import 'dart:io';

import 'package:args/command_runner.dart';

import '../app.dart';
import '../database.dart';
import '../shared/clean.dart';
import '../shared/exit_code.dart';
import '../shared/fetch_webpage.dart';

/// Add a new bookmark
class AddCommand extends Command<int> {
  final Context _ctx;

  /// Creates a new AddCommand
  AddCommand(this._ctx) {
    argParser.addOption('tags', abbr: 't', help: 'Tags for the bookmark, comma separated');
  }

  @override
  String get description => 'Add a new bookmark';

  @override
  String get name => 'add';

  // @override
  // String get usage => '${_ctx.appInfo.appName} add <url> [name]';

  // @override
  // void printUsage() {
  //   print('add usage');
  // }

  @override
  Future<int> run() async {
    final options = argResults!;

    if (options.rest.isEmpty) {
      usageException('must specify an URL');
    }

    if (options.rest.length > 1) {
      usageException('too many arguments');
    }

    var exitCode = ExitCode.success.value;
    final database = AppDatabase();

    try {
      final uri = cleanUrl(uri: Uri.parse(options.rest[0]));
      final meta = await fetchWebpage(
        uri: uri,
        userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:134.0) Gecko/20100101 Firefox/134.0',
      );
      Uri? finalUrl;
      if (meta.finalUrl != null) {
        finalUrl = cleanUrl(uri: meta.finalUrl!);
      }

      await database.transaction(() async {
        final tags = <String>[];
        if (options['tags'] != null) {
          final tagsToAdd = options['tags'] as String;
          tags.addAll(tagsToAdd.split(','));
        }

        await database.addBookmark(
          url: meta.url.toString(),
          title: meta.title,
          description: meta.description,
          tags: tags,
        );
      });

      stdout.writeln('Bookmark added\n'
          'url: ${meta.url}\n'
          'finalUrl: ${finalUrl ?? 'none'}\n'
          'title: ${meta.title}\n'
          'description: ${meta.description}\n'
          'tags: ${options['tags'] ?? 'none'}\n');
    } on WebpageMetadataException catch (e) {
      stderr.writeln('HTTP Error: ${e.message} (${e.statusCode})');
      exitCode = ExitCode.error.value;
    } catch (e) {
      stderr.writeln(e);
      exitCode = ExitCode.error.value;
    } finally {
      await database.close();
    }

    return exitCode;
  }
}
