import 'dart:convert';
import 'dart:typed_data';

import 'package:dmarks/dmarks.dart';
import 'package:dmarks/src/core/bookmarks.dart';
import 'package:dmarks/src/db/database.dart';
import 'package:dmarks/src/db/store.dart';
import 'package:dmarks/src/server/app.dart';
import 'package:dmarks/src/server/assets.dart';
import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

class _OnePage implements AssetSource {
  @override
  String get description => 'one page';

  @override
  Asset? lookup(String path) =>
      path == '/index.html' ? Asset('text/html', 'x', Uint8List.fromList(utf8.encode('page'))) : null;
}

const _port = 8080;

void main() {
  late Database db;
  late Handler server;
  late List<String> logged;

  setUp(() {
    db = openMemoryDatabase();
    logged = [];
    final app = appHandler(assets: _OnePage(), marks: Bookmarks(Store(db)), sqliteVersion: '3.99.0');
    server = serverHandler(app, port: _port, log: logged.add);
  });
  tearDown(() => db.close());

  /// Sends a request as the web UI would: right Host, and a JSON body when
  /// [body] is given (a string is sent as is).
  Future<Response> send(String method, String path, {Object? body, Map<String, String> headers = const {}}) async =>
      await server(
        Request(
          method,
          Uri.parse('http://localhost:$_port$path'),
          headers: {'host': 'localhost:$_port', if (body != null) 'content-type': 'application/json', ...headers},
          body: body is String ? body : (body == null ? null : jsonEncode(body)),
        ),
      );

  Future<Object?> json(Response res) async => jsonDecode(await res.readAsString());

  Future<Map<String, Object?>> ok(Future<Response> sent, [int status = 200]) async {
    final res = await sent;
    final body = await json(res);
    expect(res.statusCode, status, reason: '$body');
    expect(res.headers['content-type'], 'application/json');
    return body! as Map<String, Object?>;
  }

  Future<Map<String, Object?>> fails(Future<Response> sent, int status) async {
    final res = await sent;
    final body = await json(res);
    expect(res.statusCode, status, reason: '$body');
    expect(body, containsPair('error', isA<String>()));
    return body! as Map<String, Object?>;
  }

  Future<int> add(String url, {List<String> tags = const [], bool toRead = false}) async {
    final b = await ok(send('POST', '/api/bookmarks', body: {'url': url, 'tags': tags, 'toRead': toRead}), 201);
    return b['id']! as int;
  }

  group('site', () {
    test('GET /api/info gives the versions', () async {
      expect(await ok(send('GET', '/api/info')), {'version': version, 'sqlite': '3.99.0'});
    });

    test('an unknown API path is a JSON 404', () async {
      expect(await fails(send('GET', '/api/nope'), 404), {'error': 'Not found'});
      await fails(send('GET', '/api/bookmarks/abc'), 404);
      await fails(send('GET', '/api/bookmarks/01'), 404);
    });

    test('a known path with the wrong method is a 405 naming the right ones', () async {
      final res = await send('PUT', '/api/bookmarks', body: <String, Object?>{});
      expect(res.statusCode, 405);
      expect(res.headers['allow'], 'GET, POST');
    });

    test('UI, API and error responses all carry the security headers', () async {
      for (final res in [
        await send('GET', '/'),
        await send('GET', '/api/info'),
        await send('GET', '/', headers: {'host': 'evil.example'}),
      ]) {
        expect(res.headers['content-security-policy'], "default-src 'self'; frame-ancestors 'none'");
        expect(res.headers['referrer-policy'], 'no-referrer');
        expect(res.headers['x-content-type-options'], 'nosniff');
      }
      expect(await (await send('GET', '/')).readAsString(), 'page');
    });

    test('defaultHeaders lets a route override a header without dropping the rest', () async {
      final h = const Pipeline()
          .addMiddleware(defaultHeaders(securityHeaders))
          .addHandler((_) => Response.ok('ok', headers: {'referrer-policy': 'same-origin'}));
      final res = await h(Request('GET', Uri.parse('http://localhost:$_port/')));
      expect(res.headers['referrer-policy'], 'same-origin');
      expect(res.headers['x-content-type-options'], 'nosniff');
      expect(res.headers['content-security-policy'], "default-src 'self'; frame-ancestors 'none'");
    });

    test('API answers are never cached', () async {
      expect((await send('GET', '/api/stats')).headers['cache-control'], 'no-store');
    });
  });

  group('bookmarks', () {
    test('add, get, list', () async {
      final res = await send(
        'POST',
        '/api/bookmarks',
        body: {
          'url': 'HTTPS://A.example',
          'tags': ['Dart'],
        },
      );
      expect(res.statusCode, 201);
      final added = (await json(res))! as Map<String, Object?>;
      expect(added['url'], 'https://a.example/');
      expect(added['tags'], ['dart']);
      expect(res.headers['location'], '/api/bookmarks/${added['id']}');

      expect(await ok(send('GET', '/api/bookmarks/${added['id']}')), added);
      final page = await ok(send('GET', '/api/bookmarks'));
      expect(page['total'], 1);
      expect(page['items'], [added]);
    });

    test('list takes the query parameters, and refuses bad ones', () async {
      await add('https://a.example/', tags: ['x'], toRead: true);
      await add('https://b.example/', tags: ['y']);
      await add('https://c.example/dart', tags: ['x']);
      Future<List<Object?>> urls(String query) async {
        final page = await ok(send('GET', '/api/bookmarks?$query'));
        return [for (final b in page['items']! as List<Object?>) (b! as Map<String, Object?>)['url']];
      }

      expect(await urls('tag=x&sort=title'), ['https://a.example/', 'https://c.example/dart']);
      expect(await urls('toRead=true'), ['https://a.example/']);
      expect(await urls('q=dart'), ['https://c.example/dart']);
      expect(await urls('url=${Uri.encodeQueryComponent('HTTPS://C.example/dart?utm_source=x')}'), [
        'https://c.example/dart',
      ]);
      final page = await ok(send('GET', '/api/bookmarks?limit=1&offset=1'));
      expect(((page['items']! as List).length, page['total']), (1, 3));

      await fails(send('GET', '/api/bookmarks?limit=0'), 400);
      await fails(send('GET', '/api/bookmarks?colour=red'), 400);
      await fails(send('GET', '/api/bookmarks?tag=a,b'), 400);
      await fails(send('GET', '/api/bookmarks?url=about:blank'), 400);
    });

    test('adding a URL that exists is a 409 naming that bookmark', () async {
      final id = await add('https://a.example/');
      await send('DELETE', '/api/bookmarks/$id');
      expect(await fails(send('POST', '/api/bookmarks', body: {'url': 'https://A.example'}), 409), {
        'error': 'Bookmark $id already has https://a.example/ (deleted)',
        'existing': {'id': id, 'deleted': true},
      });
    });

    test('bad bodies and URLs are 400', () async {
      await fails(send('POST', '/api/bookmarks', body: {'title': 'no url'}), 400);
      await fails(send('POST', '/api/bookmarks', body: {'url': 'ftp://a.example/'}), 400);
      await fails(send('POST', '/api/bookmarks', body: {'url': 'not a url'}), 400);
      await fails(
        send(
          'POST',
          '/api/bookmarks',
          body: {
            'url': 'https://a.example/',
            'tags': ['a,b'],
          },
        ),
        400,
      );
      await fails(send('POST', '/api/bookmarks', headers: {'content-type': 'application/json'}), 400);
      await fails(send('POST', '/api/bookmarks', body: '{"url": '), 400);
    });

    test('patch changes only the fields given', () async {
      final id = await add('https://a.example/');
      final b = await ok(send('PATCH', '/api/bookmarks/$id', body: {'title': ' New ', 'favorite': true}));
      expect((b['title'], b['favorite'], b['url']), ('New', true, 'https://a.example/'));
    });

    test('patching the URL to one another bookmark has is a 409, not a merge', () async {
      await add('https://a.example/');
      final id = await add('https://b.example/');
      await fails(send('PATCH', '/api/bookmarks/$id', body: {'url': 'https://a.example/'}), 409);
      await fails(send('PATCH', '/api/bookmarks/$id', body: {'url': null}), 400);
    });

    test('delete moves to the trash and restore brings back', () async {
      final id = await add('https://a.example/');
      expect((await ok(send('DELETE', '/api/bookmarks/$id')))['deletedAt'], isNotNull);
      expect((await ok(send('GET', '/api/bookmarks')))['total'], 0);
      expect((await ok(send('GET', '/api/bookmarks?state=deleted')))['total'], 1);
      expect(
        (await ok(
          send('POST', '/api/bookmarks/$id/restore', headers: {'content-type': 'application/json'}),
        ))['deletedAt'],
        isNull,
      );
    });

    test('a missing bookmark is a 404', () async {
      await fails(send('GET', '/api/bookmarks/99'), 404);
      await fails(send('PATCH', '/api/bookmarks/99', body: {'title': 'x'}), 404);
      await fails(send('DELETE', '/api/bookmarks/99'), 404);
    });

    test('stats', () async {
      await add('https://a.example/', toRead: true);
      final id = await add('https://b.example/');
      await send('DELETE', '/api/bookmarks/$id');
      expect(await ok(send('GET', '/api/stats')), {
        'active': 1,
        'toRead': 1,
        'favorites': 0,
        'invalid': 0,
        'trash': 1,
        'untagged': 1,
      });
    });
  });

  group('tags', () {
    test('add to and remove from a bookmark', () async {
      final id = await add('https://a.example/', tags: ['a']);
      final b = await ok(
        send(
          'POST',
          '/api/bookmarks/$id/tags',
          body: {
            'tags': ['Web Dev', 'b'],
          },
        ),
      );
      expect(b['tags'], ['a', 'b', 'web dev']);
      final c = await ok(send('DELETE', '/api/bookmarks/$id/tags/web%20dev'));
      expect(c['tags'], ['a', 'b']);
      await fails(send('POST', '/api/bookmarks/$id/tags', body: {'tags': 'b'}), 400);
    });

    test('a tag with a slash is one path segment', () async {
      final id = await add('https://a.example/', tags: ['ci/cd', 'x']);
      expect((await ok(send('DELETE', '/api/bookmarks/$id/tags/ci%2Fcd')))['tags'], ['x']);
    });

    test('the tags of the bookmarks a query matches', () async {
      await add('https://a.example/', tags: ['a', 'b']);
      await add('https://b.example/', tags: ['b']);
      expect(await json(await send('GET', '/api/bookmarks/tags?tag=a&tagMatch=all')), [
        {'name': 'a', 'count': 1},
        {'name': 'b', 'count': 1},
      ]);
      expect(await json(await send('GET', '/api/bookmarks/tags')), [
        {'name': 'b', 'count': 2},
        {'name': 'a', 'count': 1},
      ]);
      await fails(send('GET', '/api/bookmarks/tags?nope=1'), 400);
    });

    test('bulk changes by ids or by query', () async {
      final a = await add('https://a.example/', tags: ['a']);
      final b = await add('https://b.example/', tags: ['a', 'b']);
      expect(
        await json(
          await send(
            'POST',
            '/api/bookmarks/bulk',
            body: {
              'query': {
                'tag': ['a'],
              },
              'addTags': ['c'],
              'removeTags': ['a'],
              'toRead': true,
            },
          ),
        ),
        {
          'ids': [b, a],
        },
      );
      final got = await ok(send('GET', '/api/bookmarks/$b'));
      expect(got['tags'], ['b', 'c']);
      expect(got['toRead'], isTrue);
      expect(
        await json(
          await send(
            'POST',
            '/api/bookmarks/bulk',
            body: {
              'ids': [a],
              'trash': true,
            },
          ),
        ),
        {
          'ids': [a],
        },
      );
      await fails(send('POST', '/api/bookmarks/bulk', body: {'trash': true}), 400);
      await fails(
        send(
          'POST',
          '/api/bookmarks/bulk',
          body: {
            'ids': [a],
            'query': <String, Object?>{},
          },
        ),
        400,
      );
      await fails(
        send(
          'POST',
          '/api/bookmarks/bulk',
          body: {
            'query': {'tag': 'a'},
          },
        ),
        400,
      );
      await fails(
        send(
          'POST',
          '/api/bookmarks/bulk',
          body: {
            'ids': [999],
            'trash': true,
          },
        ),
        404,
      );
    });

    Future<List<Map<String, Object?>>> tagList() async => [
      for (final t in (await json(await send('GET', '/api/tags')))! as List<Object?>) t! as Map<String, Object?>,
    ];

    test('list, rename (merging), delete', () async {
      await add('https://a.example/', tags: ['a', 'b']);
      await add('https://b.example/', tags: ['b']);
      final tags = await tagList();
      expect(
        [
          for (final t in tags) {'name': t['name'], 'count': t['count'], 'oftenWith': t['oftenWith']},
        ],
        [
          {
            'name': 'a',
            'count': 1,
            'oftenWith': ['b'],
          },
          {
            'name': 'b',
            'count': 2,
            'oftenWith': ['a'],
          },
        ],
      );
      expect(tags.map((t) => DateTime.parse(t['lastUsed']! as String)), everyElement(isA<DateTime>()));
      expect((await send('PATCH', '/api/tags/a', body: {'name': 'B'})).statusCode, 204);
      expect(
        [
          for (final t in await tagList()) {'name': t['name'], 'count': t['count'], 'oftenWith': t['oftenWith']},
        ],
        [
          {'name': 'b', 'count': 2, 'oftenWith': <String>[]},
        ],
      );
      expect((await send('DELETE', '/api/tags/b')).statusCode, 204);
      expect(await json(await send('GET', '/api/tags')), isEmpty);
      await fails(send('DELETE', '/api/tags/b'), 404);
      await fails(send('PATCH', '/api/tags/nope', body: {'name': 'x'}), 404);
      await fails(send('PATCH', '/api/tags/nope', body: {'name': ''}), 400);
    });
  });

  group('refuses web pages', () {
    for (final host in ['evil.example:8080', 'localhost:9999', 'localhost']) {
      test('Host $host', () async {
        await fails(send('GET', '/', headers: {'host': host}), 403);
        await fails(send('GET', '/api/bookmarks', headers: {'host': host}), 403);
      });
    }

    for (final host in ['127.0.0.1:8080', '[::1]:8080', 'LOCALHOST:8080']) {
      test('but accepts Host $host', () async {
        expect((await send('GET', '/api/stats', headers: {'host': host})).statusCode, 200);
      });
    }

    test('a foreign Origin', () async {
      await fails(
        send(
          'POST',
          '/api/bookmarks',
          body: {'url': 'https://a.example/'},
          headers: {'origin': 'https://evil.example'},
        ),
        403,
      );
      await fails(send('GET', '/api/bookmarks', headers: {'origin': 'null'}), 403);
      expect((await ok(send('GET', '/api/stats')))['active'], 0);
    });

    test('but accepts its own Origin, or none', () async {
      await ok(
        send(
          'POST',
          '/api/bookmarks',
          body: {'url': 'https://a.example/'},
          headers: {'origin': 'http://localhost:8080'},
        ),
        201,
      );
      await ok(send('POST', '/api/bookmarks', body: {'url': 'https://b.example/'}), 201);
    });

    test('a body that is not declared JSON', () async {
      for (final type in ['application/x-www-form-urlencoded', 'text/plain', 'multipart/form-data; boundary=x']) {
        await fails(
          send('POST', '/api/bookmarks', body: {'url': 'https://a.example/'}, headers: {'content-type': type}),
          403,
        );
      }
      await fails(send('POST', '/api/bookmarks/1/restore'), 403);
      expect((await ok(send('GET', '/api/stats')))['active'], 0);
      await ok(
        send(
          'POST',
          '/api/bookmarks',
          body: {'url': 'https://a.example/'},
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
        201,
      );
    });
  });

  group('log', () {
    test('has failed API requests and refusals, not successes or pages', () async {
      await send('GET', '/api/stats');
      await send('GET', '/');
      await send('GET', '/api/bookmarks/9');
      await send('GET', '/', headers: {'host': 'evil.example'});
      expect(logged, ['GET /api/bookmarks/9 404', 'GET / 403']);
    });

    test('an error is a 500, logged with its stack', () async {
      db.execute('DROP TABLE bookmark_tags');
      final res = await send('GET', '/api/tags');
      expect(res.statusCode, 500);
      expect(await json(res), {'error': 'Internal error'});
      expect(logged.single, startsWith('GET /api/tags 500: SqliteException'));
    });
  });
}
