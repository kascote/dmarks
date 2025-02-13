import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:punycode_converter/punycode_converter.dart' as puny;

import '../app.dart';
import '../database.dart';
import '../extensions/arg_results.dart';
import '../shared/clean.dart';
import '../shared/exit_code.dart';
import '../shared/fetch_webpage.dart';

/// Add a new bookmark
class AddCommand extends Command<int> {
  final Context _ctx;

  /// Creates a new AddCommand
  AddCommand(this._ctx) {
    argParser
      ..addOption('url', abbr: 'u', help: 'URL to add', mandatory: true)
      ..addOption(
        'tags',
        abbr: 't',
        help: 'Tags for the bookmark, comma separated, enclose in quotes for a correct parse',
      );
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

    if (!options.wasParsed('url')) usageException('Must specify a URL');

    var url = Uri.tryParse(options['url'] as String);
    if (url == null) usageException('Invalid URL');
    url = url.punyEncoded;

    var exitCode = ExitCode.success.value;
    final database = AppDatabase();

    try {
      final uri = cleanUrl(uri: url);

      final uriExists = await database.bookmarkExists(url: uri.toString());
      if (uriExists != null) {
        stderr.writeln('Bookmark already exists');
        return ExitCode.error.value;
      }

      final meta = await fetchWebpage(
        uri: uri,
        userAgent: _ctx.config.userAgent,
      );

      /// to get the final redirect URL
      Uri? finalUrl;
      if (meta.finalUrl != null) {
        finalUrl = cleanUrl(uri: meta.finalUrl!);
      }

      var bookmarkId = 0;
      await database.transaction(() async {
        final tags = options.getList('tags');

        bookmarkId = await database.addBookmark(
          url: finalUrl?.toString() ?? meta.url.toString(),
          title: meta.title,
          description: meta.description,
          tags: tags,
        );
      });

      stdout.writeln(
        'id: $bookmarkId\n'
        'url: ${meta.url}\n'
        'finalUrl: ${finalUrl ?? 'same'}\n'
        'title: ${meta.title}\n'
        'description: ${meta.description}\n'
        'tags: ${options['tags'] ?? 'none'}\n',
      );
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
