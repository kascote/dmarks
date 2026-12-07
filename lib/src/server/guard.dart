import 'package:shelf/shelf.dart';

import 'json.dart';

/// Keeps web pages out. The server has no login: any local process may use
/// it (it could read the database file anyway), so the threat is a website
/// open in the browser making requests to localhost. Every request must:
///
/// - name this server in `Host` (`localhost`, `127.0.0.1` or `[::1]` with
///   [port]), which defeats DNS rebinding;
/// - if it has an `Origin` (browsers send one cross-site), have one of
///   those origins; tools like curl send none;
/// - for `POST`, `PUT` and `PATCH`, be `Content-Type: application/json`,
///   which a form cannot send and a script on another site cannot send
///   without a CORS preflight, which this server never grants.
///
/// Anything else gets a 403.
Middleware localOnly({required int port}) {
  final hosts = {
    for (final name in ['localhost', '127.0.0.1', '[::1]']) ...['$name:$port', if (port == 80) name],
  };
  final origins = {for (final h in hosts) 'http://$h'};
  return (inner) => (request) {
    final host = request.headers['host']?.toLowerCase();
    if (host == null || !hosts.contains(host)) return errorResponse(403, 'Unexpected Host: ${host ?? 'none'}');
    final origin = request.headers['origin']?.toLowerCase();
    if (origin != null && !origins.contains(origin)) return errorResponse(403, 'Cross-origin request refused');
    if (_hasBody(request.method) && !_isJson(request.headers['content-type'])) {
      return errorResponse(403, 'The body must be Content-Type: application/json');
    }
    return inner(request);
  };
}

bool _hasBody(String method) => method == 'POST' || method == 'PUT' || method == 'PATCH';

bool _isJson(String? contentType) =>
    contentType != null && contentType.split(';').first.trim().toLowerCase() == 'application/json';
