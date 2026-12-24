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

/// Headers on every response: scripts, styles and requests only from this
/// server, never inside a frame; no content-type guessing; and no `Referer`,
/// so a bookmark opened from the UI never sees the UI's URL (which may hold
/// a search).
const securityHeaders = {
  'content-security-policy': "default-src 'self'; frame-ancestors 'none'",
  'x-content-type-options': 'nosniff',
  'referrer-policy': 'no-referrer',
};

/// Adds [defaults] to every response for any header the handler did not
/// already set, so a specific route can override one.
Middleware defaultHeaders(Map<String, String> defaults) =>
    (inner) => (request) async {
      final response = await inner(request);
      final missing = {
        for (final MapEntry(:key, :value) in defaults.entries)
          if (!response.headers.containsKey(key)) key: value,
      };
      return missing.isEmpty ? response : response.change(headers: missing);
    };

/// [app] as the server runs it on [port]: adding [securityHeaders] as defaults,
/// logging to [log] ([serverLog]), and refusing requests from web pages
/// ([localOnly]).
Handler serverHandler(Handler app, {required int port, required void Function(String line) log}) => const Pipeline()
    .addMiddleware(defaultHeaders(securityHeaders))
    .addMiddleware(serverLog(log))
    .addMiddleware(localOnly(port: port))
    .addHandler(app);
