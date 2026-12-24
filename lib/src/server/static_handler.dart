import 'package:shelf/shelf.dart';

import 'assets.dart';

/// Headers on every page and file: scripts, styles and requests only from
/// this server, never inside a frame; no content-type guessing; and no
/// `Referer`, so a bookmark opened from the UI never sees the UI's URL
/// (which may hold a search).
const securityHeaders = {
  'content-security-policy': "default-src 'self'; frame-ancestors 'none'",
  'x-content-type-options': 'nosniff',
  'referrer-policy': 'no-referrer',
};

/// Serves [source]. `/` maps to `/index.html`, a path without an extension to
/// its `.html` page (`/add` → `/add.html`), and any other extensionless path
/// falls back to `/index.html` for client-side routes (`/favorites`, `/tags`).
/// Responses carry an ETag and `no-cache`, so the browser revalidates and gets
/// a 304 when unchanged.
Handler staticHandler(AssetSource source) {
  return (Request request) {
    if (request.method != 'GET' && request.method != 'HEAD') {
      return Response(405, headers: {'allow': 'GET, HEAD', ...securityHeaders});
    }
    final path = request.url.path.isEmpty ? '/index.html' : '/${request.url.path}';
    final asset =
        source.lookup(path) ??
        (_hasExtension(path) ? null : source.lookup('$path.html') ?? source.lookup('/index.html'));
    if (asset == null) {
      return Response.notFound('Not found', headers: {'content-type': 'text/plain; charset=utf-8', ...securityHeaders});
    }

    final etag = '"${asset.etag}"';
    final headers = {'etag': etag, 'cache-control': 'no-cache', 'content-type': asset.contentType, ...securityHeaders};
    if (request.headers['if-none-match'] == etag) {
      return Response.notModified(headers: headers);
    }
    return Response.ok(asset.bytes, headers: headers);
  };
}

bool _hasExtension(String path) => path.substring(path.lastIndexOf('/') + 1).contains('.');
