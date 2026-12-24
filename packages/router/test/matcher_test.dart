import 'package:router/matcher.dart';
import 'package:test/test.dart';

void main() {
  group('specificity and precedence', () {
    test('static segment beats :param regardless of registration order', () {
      final paramFirst = RouteMatcher<String>([
        const Route('/users/:id', 'user'),
        const Route('/users/profile', 'profile'),
      ]);
      final staticFirst = RouteMatcher<String>([
        const Route('/users/profile', 'profile'),
        const Route('/users/:id', 'user'),
      ]);

      for (final matcher in [paramFirst, staticFirst]) {
        final profile = matcher.match('/users/profile');
        expect(profile?.data, 'profile');
        expect(profile?.params, isEmpty);

        final user = matcher.match('/users/42');
        expect(user?.data, 'user');
        expect(user?.params, {'id': '42'});
      }
    });

    test('backtracks from a partial static branch into a matching :param branch', () {
      final matcher = RouteMatcher<String>([
        const Route('/users/profile/settings', 'profileSettings'),
        const Route('/users/:id/edit', 'editUser'),
      ]);

      final hit = matcher.match('/users/profile/edit');
      expect(hit?.data, 'editUser');
      expect(hit?.params, {'id': 'profile'});

      expect(matcher.match('/users/profile/settings')?.data, 'profileSettings');
      expect(matcher.match('/users/profile/unknown'), isNull);
    });

    test('earlier static segment beats later static segment', () {
      final matcher = RouteMatcher<String>([
        const Route('/a/:x/c', 'paramFirst'),
        const Route('/a/b/:y', 'staticFirst'),
      ]);

      final hit = matcher.match('/a/b/c');
      expect(hit?.data, 'staticFirst');
      expect(hit?.params, {'y': 'c'});
    });

    test('exact route and :param beat wildcard, deepest wildcard beats shallow wildcard', () {
      final matcher = RouteMatcher<String>([
        const Route('/*', 'rootCatchAll'),
        const Route('/files/*', 'filesCatchAll'),
        const Route('/files/:id', 'fileById'),
        const Route('/files', 'filesIndex'),
      ]);

      expect(matcher.match('/files')?.data, 'filesIndex');
      expect(matcher.match('/files/42')?.data, 'fileById');
      expect(matcher.match('/files/42')?.params, {'id': '42'});

      final nested = matcher.match('/files/a/b/c.txt');
      expect(nested?.data, 'filesCatchAll');
      expect(nested?.params, {'*': 'a/b/c.txt'});

      final other = matcher.match('/unknown/path');
      expect(other?.data, 'rootCatchAll');
      expect(other?.params, {'*': 'unknown/path'});
    });

    test('wildcard matches zero trailing segments when no exact route exists', () {
      final matcher = RouteMatcher<String>([const Route('/docs/*path', 'docs')]);

      expect(matcher.match('/docs')?.params, {'path': ''});
      expect(matcher.match('/docs/')?.params, {'path': ''});
      expect(matcher.match('/docs/guide/intro')?.params, {'path': 'guide/intro'});
    });

    test('supports different parameter names on sibling subtrees', () {
      final matcher = RouteMatcher<String>([
        const Route('/users/:id/posts', 'posts'),
        const Route('/users/:userId/settings', 'settings'),
      ]);

      expect(matcher.match('/users/7/posts')?.params, {'id': '7'});
      expect(matcher.match('/users/7/settings')?.params, {'userId': '7'});
    });
  });

  group('normalization, encoding and literal characters', () {
    test('normalizes trailing slashes and matches root', () {
      final matcher = RouteMatcher<String>([const Route('/', 'home'), const Route('/tags/', 'tags')]);

      expect(matcher.match('/')?.data, 'home');
      expect(matcher.match('/tags')?.data, 'tags');
      expect(matcher.match('/tags/')?.data, 'tags');
      expect(matcher.match('/tags///')?.data, 'tags');
    });

    test('matches literal regex metacharacters like dots and plus signs literally', () {
      final matcher = RouteMatcher<String>([const Route('/api/v1.0/info', 'v1')]);

      expect(matcher.match('/api/v1.0/info')?.data, 'v1');
      expect(matcher.match('/api/v1X0/info'), isNull);
    });

    test('percent-decodes captured params without splitting encoded slashes', () {
      final matcher = RouteMatcher<String>([const Route('/tags/:tag', 'tag')]);

      final hit = matcher.match('/tags/c%2Fd?q=dart%20lang#top');
      expect(hit?.data, 'tag');
      expect(hit?.params, {'tag': 'c/d'});
      expect(hit?.location.query('q'), 'dart lang');
      expect(hit?.location.hash, 'top');
    });

    test('handles malformed percent encoding safely without throwing', () {
      final matcher = RouteMatcher<String>([const Route('/tags/:tag', 'tag')]);

      expect(matcher.match('/tags/%ZZ')?.params, {'tag': '%ZZ'});
    });
  });

  group('Route.group', () {
    test('prefixes patterns, supports nesting and composes guards outer-first', () {
      final log = <String>[];
      final routes = Route.group<String>(
        '/admin',
        [
          const Route('/', 'dashboard'),
          ...Route.group(
            '/users',
            [
              Route(
                '/:id',
                'user',
                before: (_) {
                  log.add('route');
                  return const Allow();
                },
              ),
            ],
            before: (_) {
              log.add('inner');
              return const Allow();
            },
          ),
        ],
        before: (_) {
          log.add('outer');
          return const Allow();
        },
      );

      final matcher = RouteMatcher<String>(routes);
      expect(matcher.match('/admin')?.data, 'dashboard');
      final hit = matcher.match('/admin/users/9');
      expect(hit?.data, 'user');
      expect(hit?.params, {'id': '9'});

      final result = hit!.route.before!(Navigation(to: hit.location, match: hit));
      expect(result, isA<Allow>());
      expect(log, ['outer', 'inner', 'route']);
    });

    test('outer group guard short-circuits inner guards', () {
      var innerCalled = false;
      final routes = Route.group<String>('/admin', [
        Route(
          '/panel',
          'panel',
          before: (_) {
            innerCalled = true;
            return const Allow();
          },
        ),
      ], before: (_) => const Redirect('/login'));

      final hit = RouteMatcher<String>(routes).match('/admin/panel')!;
      final result = hit.route.before!(Navigation(to: hit.location, match: hit));
      expect(result, isA<Redirect>().having((r) => r.to, 'to', '/login'));
      expect(innerCalled, isFalse);
    });
  });

  group('validation and conflicts', () {
    test('rejects conflicting routes at construction time', () {
      expect(
        () => RouteMatcher<String>([const Route('/users/:id', 'a'), const Route('/users/:name', 'b')]),
        throwsArgumentError,
      );
      expect(
        () => RouteMatcher<String>([const Route('/files/*', 'a'), const Route('/files/*rest', 'b')]),
        throwsArgumentError,
      );
      expect(
        () => RouteMatcher<String>([const Route('/about', 'a'), const Route('/about/', 'b')]),
        throwsArgumentError,
      );
    });

    test('rejects malformed route patterns', () {
      for (final bad in [
        'users',
        '/users?a=1',
        '/users#top',
        '/users//profile',
        '/users/:/edit',
        '/users/:1bad',
        '/users/:id/posts/:id',
        '/files/*/edit',
        '/files/*1bad',
        '/files/:rest/*rest',
      ]) {
        expect(() => RouteMatcher<String>([Route(bad, 'x')]), throwsArgumentError, reason: 'should reject "$bad"');
      }
    });
  });

  group('RouteLocation, equality and URL builders', () {
    test('parses and formats queryAll, queryMap, hash and value equality', () {
      final a = RouteLocation.parse('/bookmarks?tag=dev&tag=dart&q=hello#list');
      final b = RouteLocation(
        path: '/bookmarks/',
        queryAll: const {
          'tag': ['dev', 'dart'],
          'q': ['hello'],
        },
        hash: 'list',
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.query('tag'), 'dev');
      expect(a.queryAll['tag'], ['dev', 'dart']);
      expect(a.queryMap, {'tag': 'dev', 'q': 'hello'});
      expect(a.toUrl(), '/bookmarks?tag=dev&tag=dart&q=hello#list');
      expect(RouteLocation.parse('/bookmarks?tag=dart&tag=dev&q=hello#list'), isNot(a));
    });

    test('buildPath and buildUrl percent-encode parameters and round-trip', () {
      final url = buildUrl(
        '/users/:id/files/*path',
        params: {'id': 'a/b', 'path': 'docs/my file.md'},
        query: {
          'tag': ['x', 'y'],
          'q': 'hi',
        },
        hash: '#sec',
      );
      expect(url, '/users/a%2Fb/files/docs/my%20file.md?tag=x&tag=y&q=hi#sec');

      final matcher = RouteMatcher<String>([const Route('/users/:id/files/*path', 'file')]);
      final hit = matcher.match(url);
      expect(hit?.params, {'id': 'a/b', 'path': 'docs/my file.md'});
      expect(hit?.location.queryAll['tag'], ['x', 'y']);
      expect(hit?.location.hash, 'sec');
    });

    test('buildPath throws when a required param is missing', () {
      expect(() => buildPath('/users/:id'), throwsArgumentError);
      expect(() => buildPath('/users/:id', params: {'id': ''}), throwsArgumentError);
    });
  });
}
