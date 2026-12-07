import 'dart:convert';
import 'dart:io';

import 'package:dmarks/src/fetch/charset.dart';
import 'package:dmarks/src/fetch/fetch.dart';
import 'package:dmarks/src/fetch/meta.dart';
import 'package:test/test.dart';

import 'support/fixture_server.dart';

void main() {
  group('pageMeta', () {
    test('title and description, whitespace collapsed', () {
      final m = pageMeta('''
        <html><head><title>
          Dart   language
        </title><meta name="Description" content=" Fast  apps "></head><body></body></html>''');
      expect(m, (title: 'Dart language', description: 'Fast apps'));
    });

    test('falls back to Open Graph', () {
      final m = pageMeta(
        '<head><title> </title><meta property="og:title" content="OG title"> '
        '<meta property="og:description" content="OG text"></head>',
      );
      expect(m, (title: 'OG title', description: 'OG text'));
    });

    test('nothing found is empty', () {
      expect(pageMeta('<p>hello'), (title: '', description: ''));
    });
  });

  group('decodeHtml', () {
    final cafe = [0x63, 0x61, 0x66, 0xe9, 0x20, 0x93, 0x71, 0x94]; // café “q” in windows-1252

    test('charset from the header', () {
      expect(decodeHtml(cafe, declared: 'ISO-8859-1'), 'café “q”');
    });

    test('charset from a <meta>, either form', () {
      final meta = latin1.encode('<meta charset="windows-1252">');
      expect(decodeHtml([...meta, ...cafe]), endsWith('café “q”'));
      final equiv = latin1.encode('<meta http-equiv="Content-Type" content="text/html; charset=iso-8859-1">');
      expect(decodeHtml([...equiv, ...cafe]), endsWith('café “q”'));
    });

    test('UTF-8 by default, malformed bytes allowed, BOM dropped', () {
      expect(decodeHtml([0xef, 0xbb, 0xbf, ...utf8.encode('ñ')]), 'ñ');
      expect(decodeHtml(cafe), startsWith('caf�'));
      expect(decodeHtml(utf8.encode('ñ'), declared: 'shift_jis'), 'ñ');
    });
  });

  group('PageFetcher', () {
    late FixtureServer server;
    late PageFetcher fetcher;

    setUp(() async {
      server = await FixtureServer.start({
        '/page': html('<title>Page</title><meta name="description" content="About">'),
        '/latin1': (request) {
          request.response
            ..headers.set(HttpHeaders.contentTypeHeader, 'text/html; charset=iso-8859-1')
            ..add(latin1.encode('<title>Olé</title>'));
        },
        '/pdf': html('%PDF-1.4 <title>no</title>', type: 'application/pdf'),
        '/gone': html('<title>Not here</title>', status: 410),
        '/error': html('<title>Oops</title>', status: 503),
        '/a': redirect('/b'),
        '/b': redirect('/page', status: 308),
        '/temp': redirect('/page', status: 302),
        '/loop': redirect('/loop'),
        '/mailto': redirect('mailto:a@example.com'),
        '/slow': (request) => Future<void>.delayed(const Duration(seconds: 2)),
        '/big': (request) {
          request.response
            ..headers.set(HttpHeaders.contentTypeHeader, 'text/html')
            ..write('<title>Big</title>')
            ..write('x' * (3 * maxBodyBytes));
        },
      });
      fetcher = PageFetcher(timeout: const Duration(milliseconds: 500));
    });
    tearDown(() async {
      fetcher.close();
      await server.close();
    });

    test('a page: status, title and description', () async {
      final f = await fetcher.fetch(server.url('/page'));
      expect((f.status, f.error, f.title, f.description, f.redirects.length), (200, null, 'Page', 'About', 0));
    });

    test('redirects are followed one by one, each status kept', () async {
      final f = await fetcher.fetch(server.url('/a'));
      expect(f.status, 200);
      expect(f.title, 'Page');
      expect([for (final r in f.redirects) (r.status, r.to.path)], [(301, '/b'), (308, '/page')]);
      expect(server.requests, ['/a', '/b', '/page']);
    });

    test('a redirect loop stops after the limit', () async {
      final f = await fetcher.fetch(server.url('/loop'));
      expect((f.status, f.error), (null, FetchError.tooManyRedirects));
      expect(f.redirects, hasLength(maxRedirects));
      expect(f.error!.isNetwork, isFalse);
    });

    test('a redirect to another scheme is an error', () async {
      final f = await fetcher.fetch(server.url('/mailto'));
      expect(f.error, FetchError.badRedirect);
    });

    test('an error status: no title read', () async {
      final gone = await fetcher.fetch(server.url('/gone'));
      expect((gone.status, gone.title), (410, ''));
      expect((await fetcher.fetch(server.url('/error'))).status, 503);
      expect((await fetcher.fetch(server.url('/missing'))).status, 404);
    });

    test('a page in Latin-1', () async {
      expect((await fetcher.fetch(server.url('/latin1'))).title, 'Olé');
    });

    test('a page that is not HTML is alive, without a title', () async {
      final f = await fetcher.fetch(server.url('/pdf'));
      expect((f.status, f.title), (200, ''));
    });

    test('only the first megabyte is read', () async {
      final f = await fetcher.fetch(server.url('/big'));
      expect((f.status, f.title), (200, 'Big'));
    });

    test('a slow answer times out', () async {
      final watch = Stopwatch()..start();
      final f = await fetcher.fetch(server.url('/slow'));
      expect(f.error, FetchError.timeout);
      expect(f.error!.isNetwork, isTrue);
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test('a closed port is connection refused', () async {
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = socket.port;
      await socket.close();
      final f = await fetcher.fetch('http://127.0.0.1:$port/');
      expect(f.error, FetchError.refused);
      expect(f.errorMessage, startsWith('connection refused'));
    });
  });
}
