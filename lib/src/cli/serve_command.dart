import 'dart:async';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../db/database.dart';
import '../server/app.dart';
import '../server/assets.dart';
import '../version.dart';
import 'db_command.dart';

class ServeCommand extends DbCommand {
  new() {
    argParser
      ..addOption('port', abbr: 'p', defaultsTo: '8080', help: 'Port to listen on (loopback only).')
      ..addOption(
        'web-dir',
        valueHelp: 'dir',
        help: 'Serve the UI from this directory instead of the embedded copy (development).',
      );
  }

  @override
  String get name => 'serve';

  @override
  String get description => 'Serve the web UI on http://localhost.';

  @override
  Future<int> run() async {
    final port = int.tryParse(argResults!.option('port')!);
    if (port == null || port < 0 || port > 65535) usageException('--port must be a number from 0 to 65535.');

    final webDir = argResults!.option('web-dir');
    final assets = webDir == null ? EmbeddedAssets() : DirectoryAssets(webDir);
    final path = dbPath;
    final db = openDb();
    final handler = const Pipeline()
        .addMiddleware(logRequests())
        .addHandler(appHandler(assets: assets, sqliteVersion: sqliteVersion));
    final server = await shelf_io.serve(handler, InternetAddress.loopbackIPv4, port);

    stdout
      ..writeln('dmarks $version · SQLite $sqliteVersion · UI ${assets.description}')
      ..writeln('Database $path')
      ..writeln('Listening on http://localhost:${server.port}');

    await _shutdownSignal();
    stdout.writeln('Shutting down');
    await server.close();
    db.close();
    return 0;
  }
}

/// Completes on the first SIGINT (Ctrl-C) or SIGTERM (launchd).
Future<void> _shutdownSignal() {
  final done = Completer<void>();
  final subscriptions = <StreamSubscription<ProcessSignal>>[];
  void stop(ProcessSignal _) {
    if (done.isCompleted) return;
    for (final s in subscriptions) {
      unawaited(s.cancel());
    }
    done.complete();
  }

  subscriptions
    ..add(ProcessSignal.sigint.watch().listen(stop))
    ..add(ProcessSignal.sigterm.watch().listen(stop));
  return done.future;
}
