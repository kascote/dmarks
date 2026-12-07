import 'dart:io';

import 'package:args/args.dart';
import 'package:dmarks/dmarks.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addOption(
      'port',
      abbr: 'p',
      defaultsTo: '8080',
      help: 'Port to listen on.',
    )
    ..addOption(
      'host',
      defaultsTo: '127.0.0.1',
      help: 'Address to bind. Use 0.0.0.0 to expose on the network.',
    )
    ..addOption(
      'web-dir',
      valueHelp: 'dir',
      help:
          'Serve the UI from this directory instead of the embedded copy '
          '(development: edits show on reload).',
    )
    ..addFlag('help', abbr: 'h', negatable: false);

  final ArgResults opts;
  try {
    opts = parser.parse(args);
  } on FormatException catch (e) {
    stderr.writeln('${e.message}\n\n${parser.usage}');
    exit(64);
  }
  if (opts.flag('help')) {
    stdout.writeln(
      'dmarks $version — self-contained bookmarks server\n\n${parser.usage}',
    );
    return;
  }
  final port = int.tryParse(opts.option('port')!);
  if (port == null) {
    stderr.writeln('--port must be a number');
    exit(64);
  }

  final webDir = opts.option('web-dir');
  final assets = webDir == null ? EmbeddedAssets() : DirectoryAssets(webDir);
  final handler = const Pipeline()
      .addMiddleware(logRequests())
      .addHandler(appHandler(assets: assets, store: InMemoryMarkStore()));

  final server = await shelf_io.serve(handler, opts.option('host')!, port);
  stdout.writeln('dmarks $version · UI ${assets.description}');
  stdout.writeln('Listening on http://${server.address.host}:${server.port}');

  await ProcessSignal.sigint.watch().first;
  stdout.writeln('\nShutting down');
  await server.close();
}
