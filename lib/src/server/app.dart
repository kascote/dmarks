import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../version.dart';
import 'assets.dart';
import 'static_handler.dart';

/// The whole site: `/api/...` goes to the JSON API, everything else to the
/// web UI in [assets].
///
/// The API has a single endpoint for now, `GET /api/info`.
Handler appHandler({required AssetSource assets, required String sqliteVersion}) {
  final info = jsonEncode({'version': version, 'sqlite': sqliteVersion});
  final site = staticHandler(assets);
  return (request) {
    final segments = request.url.pathSegments;
    if (segments.firstOrNull != 'api') return site(request);
    if (segments.length == 2 && segments[1] == 'info' && request.method == 'GET') {
      return _json(200, info);
    }
    return _json(404, jsonEncode({'error': 'not found'}));
  };
}

Response _json(int status, String body) => Response(status, body: body, headers: {'content-type': 'application/json'});
