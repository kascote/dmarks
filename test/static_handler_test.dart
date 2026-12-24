import 'dart:convert';
import 'dart:typed_data';

import 'package:dmarks/src/server/assets.dart';
import 'package:dmarks/src/server/static_handler.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

class _FakeAssets implements AssetSource {
  final files = {
    '/index.html': Asset('text/html; charset=utf-8', 'e1', Uint8List.fromList(utf8.encode('<title>dmarks</title>'))),
    '/add.html': Asset('text/html; charset=utf-8', 'e3', Uint8List.fromList(utf8.encode('<title>add</title>'))),
    '/style.css': Asset('text/css; charset=utf-8', 'e2', Uint8List.fromList(utf8.encode('body {}'))),
  };

  @override
  String get description => 'fake';

  @override
  Asset? lookup(String path) => files[path];
}

void main() {
  final handler = staticHandler(_FakeAssets());

  Future<Response> send(String method, String path, {Map<String, String>? headers}) async =>
      await handler(Request(method, Uri.parse('http://localhost$path'), headers: headers));

  test('/ serves index.html with an ETag and no-cache', () async {
    final res = await send('GET', '/');
    expect(res.statusCode, 200);
    expect(res.headers['content-type'], startsWith('text/html'));
    expect(res.headers['etag'], '"e1"');
    expect(res.headers['cache-control'], 'no-cache');
    expect(await res.readAsString(), contains('<title>dmarks</title>'));
  });

  test('a path without an extension serves its .html page, else falls back to index.html', () async {
    final res = await send('GET', '/add?url=https%3A%2F%2Fa.example%2F');
    expect(res.statusCode, 200);
    expect(res.headers['etag'], '"e3"');
    expect(await res.readAsString(), contains('<title>add</title>'));
    expect((await send('GET', '/add.html')).statusCode, 200);

    final spa = await send('GET', '/favorites');
    expect(spa.statusCode, 200);
    expect(spa.headers['etag'], '"e1"');
    expect(await spa.readAsString(), contains('<title>dmarks</title>'));

    expect((await send('GET', '/add.css')).statusCode, 404);
  });

  test('a matching If-None-Match gives 304', () async {
    final res = await send('GET', '/style.css', headers: {'if-none-match': '"e2"'});
    expect(res.statusCode, 304);
  });

  test('a stale If-None-Match gives the file', () async {
    final res = await send('GET', '/style.css', headers: {'if-none-match': '"old"'});
    expect(res.statusCode, 200);
  });

  test('HEAD is allowed', () async {
    expect((await send('HEAD', '/style.css')).statusCode, 200);
  });

  test('an unknown file is 404', () async {
    expect((await send('GET', '/nope.js')).statusCode, 404);
  });

  test('other methods are 405', () async {
    final res = await send('POST', '/');
    expect(res.statusCode, 405);
    expect(res.headers['allow'], 'GET, HEAD');
  });
}
