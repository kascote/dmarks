import 'dart:async';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../core/bookmarks.dart';
import '../db/database.dart';
import '../db/store.dart';
import '../server/app.dart';
import '../server/assets.dart';
import '../server/log.dart';
import '../server/upgrade.dart';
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
      )
      ..addFlag('open', negatable: false, help: 'Open the UI in the default browser once listening.');
  }

  @override
  String get name => 'serve';

  @override
  String get description =>
      'Serve the web UI and its API on http://localhost.\n\n'
      'Only this computer can reach it, and web pages cannot use it. Logs start-up, errors and failed API '
      'requests. `dmarks service install` runs it at login instead.';

  @override
  Future<int> run() async {
    final port = intOption('port', max: 65535)!;
    final webDir = args.option('web-dir');
    final assets = webDir == null ? EmbeddedAssets() : DirectoryAssets(webDir);
    final path = dbPath;
    final db = openDb();
    try {
      final server = await _bind(port);
      if (server == null) return 1;
      // Clear dart:io's built-in defaults (text/plain Content-Type,
      // X-Frame-Options, X-XSS-Protection): responses set their own headers,
      // and the default text/plain otherwise leaks onto 204/304 responses.
      server.defaultResponseHeaders.clear();
      final log = timestamped(stdout);
      final newer = Completer<void>();
      final app = appHandler(assets: assets, marks: Bookmarks(Store(db)), sqliteVersion: sqliteVersion);
      final watched = const Pipeline()
          .addMiddleware(stopOnNewerSchema(db, onNewer: () => newer.isCompleted ? null : newer.complete()))
          .addHandler(app);
      shelf_io.serveRequests(server, serverHandler(watched, port: server.port, log: log), poweredByHeader: null);

      final url = 'http://localhost:${server.port}/';
      log('dmarks $version · SQLite $sqliteVersion · UI ${assets.description}');
      log('Database $path');
      log('Listening on $url');
      if (args.flag('open')) unawaited(Process.run('open', [url]));

      final code = await _stopped(newer.future);
      log(code == 0 ? 'Shutting down' : 'A newer dmarks upgraded the database; stopping');
      await server.close(force: true);
      return code;
    } finally {
      db.close();
    }
  }

  /// Listens on loopback [port]; `null`, after saying so, when the port is
  /// taken.
  Future<HttpServer?> _bind(int port) async {
    try {
      return await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    } on SocketException catch (e) {
      if (!_addressInUse(e)) rethrow;
      stderr
        ..writeln('Port $port is already in use. dmarks may already be running: see `dmarks service status`.')
        ..writeln('To run another one, choose a free port with --port.');
      return null;
    }
  }
}

/// EADDRINUSE: 48 on macOS, 98 on Linux.
bool _addressInUse(SocketException e) => const {48, 98}.contains(e.osError?.errorCode);

/// 0 on the first SIGINT (Ctrl-C) or SIGTERM (launchd); 1 when [newer]
/// completes first.
Future<int> _stopped(Future<void> newer) async {
  final signal = Completer<int>();
  void stop(ProcessSignal _) => signal.isCompleted ? null : signal.complete(0);
  final subscriptions = [ProcessSignal.sigint.watch().listen(stop), ProcessSignal.sigterm.watch().listen(stop)];
  try {
    return await Future.any([signal.future, newer.then((_) => 1)]);
  } finally {
    for (final s in subscriptions) {
      unawaited(s.cancel());
    }
  }
}
