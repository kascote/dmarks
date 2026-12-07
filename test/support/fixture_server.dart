import 'dart:async';
import 'dart:io';

/// A local HTTP server for fetch tests: each path is a handler. Unknown
/// paths answer 404.
final class FixtureServer {
  new _(this._server, this.routes);

  static Future<FixtureServer> start(Map<String, FutureOr<void> Function(HttpRequest request)> routes) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fixture = FixtureServer._(server, routes);
    server.listen(fixture._handle);
    return fixture;
  }

  final HttpServer _server;
  final Map<String, FutureOr<void> Function(HttpRequest request)> routes;

  /// Every request received, by path.
  final List<String> requests = [];

  String url(String path) => 'http://127.0.0.1:${_server.port}$path';

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    requests.add(request.uri.path);
    final route = routes[request.uri.path];
    try {
      if (route == null) {
        request.response.statusCode = 404;
      } else {
        await route(request);
      }
      await request.response.close();
    } on Object {
      // The client went away (a timeout test): nothing to answer.
    }
  }
}

/// A handler that answers an HTML page.
FutureOr<void> Function(HttpRequest) html(String body, {int status = 200, String type = 'text/html; charset=utf-8'}) =>
    (request) {
      request.response
        ..statusCode = status
        ..headers.set(HttpHeaders.contentTypeHeader, type)
        ..write(body);
    };

/// A handler that redirects to [location] with [status].
FutureOr<void> Function(HttpRequest) redirect(String location, {int status = 301}) => (request) {
  request.response
    ..statusCode = status
    ..headers.set(HttpHeaders.locationHeader, location);
};
