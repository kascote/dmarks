import 'package:model/model.dart';
import 'package:shelf/shelf.dart';

import '../core/bookmarks.dart';
import '../version.dart';
import 'api.dart';
import 'assets.dart';
import 'guard.dart';
import 'log.dart';
import 'static_handler.dart';

/// The whole site: `/api/...` goes to the JSON API, everything else to the
/// web UI in [assets].
Handler appHandler({required AssetSource assets, required Bookmarks marks, required String sqliteVersion}) {
  final api = apiHandler(
    marks,
    info: ServerInfo(version: version, sqlite: sqliteVersion),
  );
  final site = staticHandler(assets);
  return (request) => request.url.pathSegments.firstOrNull == 'api' ? api(request) : site(request);
}

/// [app] as the server runs it on [port]: refusing requests from web pages
/// ([localOnly]) and logging to [log] ([serverLog]).
Handler serverHandler(Handler app, {required int port, required void Function(String line) log}) =>
    const Pipeline().addMiddleware(serverLog(log)).addMiddleware(localOnly(port: port)).addHandler(app);
