import 'package:shelf/shelf.dart';

import 'assets.dart';

/// Serves [source]. `/` maps to `/index.html`. Responses carry an ETag and
/// `no-cache`, so the browser revalidates and gets a 304 when unchanged.
Handler staticHandler(AssetSource source) {
  return (Request request) {
    if (request.method != 'GET' && request.method != 'HEAD') {
      return Response(405, headers: {'allow': 'GET, HEAD'});
    }
    final path = request.url.path.isEmpty
        ? '/index.html'
        : '/${request.url.path}';
    final asset = source.lookup(path);
    if (asset == null) return Response.notFound('Not found');

    final etag = '"${asset.etag}"';
    final headers = {'etag': etag, 'cache-control': 'no-cache'};
    if (request.headers['if-none-match'] == etag) {
      return Response.notModified(headers: headers);
    }
    return Response.ok(
      asset.bytes,
      headers: {...headers, 'content-type': asset.contentType},
    );
  };
}
