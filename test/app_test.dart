import 'dart:convert';
import 'dart:typed_data';

import 'package:dmarks/dmarks.dart';
import 'package:dmarks/src/server/app.dart';
import 'package:dmarks/src/server/assets.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

class _OnePage implements AssetSource {
  @override
  String get description => 'one page';

  @override
  Asset? lookup(String path) =>
      path == '/index.html' ? Asset('text/html', 'x', Uint8List.fromList(utf8.encode('page'))) : null;
}

void main() {
  final app = appHandler(assets: _OnePage(), sqliteVersion: '3.99.0');

  Future<Response> send(String method, String path) async =>
      await app(Request(method, Uri.parse('http://localhost$path')));

  test('GET /api/info gives the versions as JSON', () async {
    final res = await send('GET', '/api/info');
    expect(res.statusCode, 200);
    expect(res.headers['content-type'], 'application/json');
    expect(jsonDecode(await res.readAsString()), {'version': version, 'sqlite': '3.99.0'});
  });

  test('an unknown API path is a JSON 404', () async {
    final res = await send('GET', '/api/nope');
    expect(res.statusCode, 404);
    expect(jsonDecode(await res.readAsString()), {'error': 'not found'});
  });

  test('anything else goes to the UI', () async {
    expect(await (await send('GET', '/')).readAsString(), 'page');
  });
}
