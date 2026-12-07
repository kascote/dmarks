import 'dart:convert';

import 'package:dmarks/dmarks.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late Handler app;
  setUp(
    () =>
        app = appHandler(assets: EmbeddedAssets(), store: InMemoryMarkStore()),
  );

  Future<Response> send(
    String method,
    String path, {
    Object? body,
    Map<String, String>? headers,
  }) async => await app(
    Request(
      method,
      Uri.parse('http://localhost$path'),
      body: body == null ? null : jsonEncode(body),
      headers: headers,
    ),
  );

  test('/ serves the embedded index.html', () async {
    final res = await send('GET', '/');
    expect(res.statusCode, 200);
    expect(res.headers['content-type'], startsWith('text/html'));
    expect(await res.readAsString(), contains('<title>dmarks</title>'));
  });

  test('matching If-None-Match gives 304', () async {
    final etag = (await send('GET', '/style.css')).headers['etag']!;
    final res = await send(
      'GET',
      '/style.css',
      headers: {'if-none-match': etag},
    );
    expect(res.statusCode, 304);
  });

  test('unknown file is 404', () async {
    expect((await send('GET', '/nope.js')).statusCode, 404);
  });

  test('add, list and delete a mark', () async {
    final created = await send(
      'POST',
      '/api/marks',
      body: {'title': 'Dart', 'url': 'https://dart.dev'},
    );
    expect(created.statusCode, 201);
    final id = jsonDecode(await created.readAsString())['id'];

    final list =
        jsonDecode(await (await send('GET', '/api/marks')).readAsString())
            as List;
    expect(list.single['title'], 'Dart');

    expect((await send('DELETE', '/api/marks/$id')).statusCode, 204);
    expect((await send('DELETE', '/api/marks/$id')).statusCode, 404);
  });

  test('invalid mark is 400', () async {
    final res = await send(
      'POST',
      '/api/marks',
      body: {'title': 'x', 'url': 'not a url'},
    );
    expect(res.statusCode, 400);
  });
}
