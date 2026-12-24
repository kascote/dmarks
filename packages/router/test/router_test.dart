@TestOn('browser')
library;

import 'dart:async';

import 'package:domkit/domkit.dart';
import 'package:observe/observe.dart';
import 'package:router/router.dart';
import 'package:test/test.dart';
import 'package:web/web.dart';

enum _Page { home, profile, user, admin, login, files }

late String _initialUrl;
late HTMLElement _root;

void main() {
  setUp(() {
    _initialUrl = '${window.location.pathname}${window.location.search}${window.location.hash}';
    window.history.replaceState(null, '', '/');
    _root = el('div', id: 'router-test-root');
    document.body!.appendChild(_root);
  });

  tearDown(() {
    _root.remove();
    window.history.replaceState(null, '', _initialUrl);
  });

  Router<_Page> makeRouter({String base = ''}) => Router<_Page>([
    const Route('/', _Page.home),
    const Route('/users/:id', _Page.user),
    const Route('/users/profile', _Page.profile),
    const Route('/admin', _Page.admin),
    const Route('/login', _Page.login),
    const Route('/files/*', _Page.files),
  ], base: base);

  test('start syncs signals from window.location and navigate updates history', () {
    window.history.replaceState(null, '', '/users/42?tab=bio#about');
    final router = makeRouter();
    final seen = <String>[];
    final scope = Disposer()
      ..add(router.start())
      ..add(
        effect(() {
          final m = router.match.value;
          seen.add('${m?.data.name ?? 'none'}:${m?.params['id'] ?? ''}');
        }),
      );

    expect(router.match.value?.data, _Page.user);
    expect(router.match.value?.params, {'id': '42'});
    expect(router.location.value.query('tab'), 'bio');
    expect(router.location.value.hash, 'about');

    expect(router.navigate('/users/profile'), isTrue);
    expect(window.location.pathname, '/users/profile');
    expect(router.match.value?.data, _Page.profile);

    // Navigating to an unmatched path sets match to null while keeping location.
    expect(router.navigate('/nope?x=1'), isTrue);
    expect(router.match.value, isNull);
    expect(router.location.value.path, '/nope');
    expect(router.location.value.query('x'), '1');

    // Navigating to the exact same URL does not notify observers again.
    expect(router.navigate('/nope?x=1'), isTrue);
    expect(seen, ['user:42', 'profile:', 'none:']);

    scope.dispose();
  });

  test('replace option updates URL without growing history', () {
    final router = makeRouter();
    final stop = router.start();
    final before = window.history.length;

    router.navigate('/users/1', replace: true);
    expect(window.location.pathname, '/users/1');
    expect(window.history.length, before);

    router.navigate('/users/2', query: {'tab': 'posts'}, hash: 'top', replace: true);
    expect(window.location.pathname, '/users/2');
    expect(window.location.search, '?tab=posts');
    expect(window.location.hash, '#top');
    expect(window.history.length, before);

    stop();
  });

  test('responds to browser back and forward (popstate) until disposed', () async {
    final router = makeRouter();
    final stop = router.start();

    router
      ..navigate('/users/1')
      ..navigate('/users/profile');
    expect(router.match.value?.data, _Page.profile);

    final popBack = _nextPopState();
    router.back();
    await popBack;
    expect(router.match.value?.data, _Page.user);
    expect(router.match.value?.params, {'id': '1'});

    final popForward = _nextPopState();
    router.forward();
    await popForward;
    expect(router.match.value?.data, _Page.profile);

    // After disposal, popstate no longer updates the router.
    stop();
    final afterDispose = _nextPopState();
    window.history.back();
    await afterDispose;
    expect(router.match.value?.data, _Page.profile);
  });

  group('guards', () {
    test('can cancel navigation and be disposed', () {
      final router = makeRouter();
      final stop = router.start();
      var blocked = true;
      final stopGuard = router.before(
        (nav) => blocked && nav.match?.data == _Page.admin ? const Cancel() : const Allow(),
      );

      expect(router.navigate('/admin'), isFalse);
      expect(window.location.pathname, '/');
      expect(router.match.value?.data, _Page.home);

      blocked = false;
      expect(router.navigate('/admin'), isTrue);
      expect(router.match.value?.data, _Page.admin);

      stopGuard();
      blocked = true;
      expect(router.navigate('/admin'), isTrue);
      stop();
    });

    test('supports redirects on navigate and initial start, and detects loops', () {
      window.history.replaceState(null, '', '/admin');
      final router = makeRouter()
        ..before((nav) {
          if (nav.match?.data == _Page.admin) {
            return const Redirect('/login?next=%2Fadmin');
          }
          return const Allow();
        });

      final stop = router.start();
      expect(router.match.value?.data, _Page.login);
      expect(window.location.pathname, '/login');
      expect(router.location.value.query('next'), '/admin');
      stop();

      // Infinite redirect loop throws StateError.
      final looping = makeRouter()
        ..before((nav) => nav.to.path == '/login' ? const Redirect('/admin') : const Redirect('/login'));
      expect(() => looping.navigate('/admin'), throwsStateError);
    });

    test('per-route before guard runs after global guards', () {
      final calls = <String>[];
      final router = Router<_Page>([
        const Route('/', _Page.home),
        Route(
          '/admin',
          _Page.admin,
          before: (nav) {
            calls.add('route:${nav.from?.path}');
            return const Cancel();
          },
        ),
      ]);
      final scope = Disposer()
        ..add(router.start())
        ..add(
          router.before((nav) {
            calls.add('global:${nav.to.path}');
            return const Allow();
          }),
        );

      expect(router.navigate('/admin'), isFalse);
      expect(calls, ['global:/admin', 'route:/']);
      scope.dispose();
    });

    test('cancelling on popstate restores the previous URL', () async {
      final router = makeRouter();
      final scope = Disposer()..add(router.start());

      router.navigate('/admin');
      expect(router.match.value?.data, _Page.admin);

      var blockLeave = true;
      scope.add(router.before((nav) => blockLeave ? const Cancel() : const Allow()));

      final popped = _nextPopState();
      router.back();
      await popped;

      expect(router.match.value?.data, _Page.admin);
      expect(window.location.pathname, '/admin');

      blockLeave = false;
      scope.dispose();
    });
  });

  group('bindLinks', () {
    test('intercepts [data-route] clicks including dynamically added elements', () {
      final router = makeRouter();
      final scope = Disposer()
        ..add(router.start())
        ..add(router.bindLinks(_root));

      final link = el<HTMLAnchorElement>('a', attrs: {'href': '/users/99?tab=info', 'data-route': ''}, text: 'User');
      final button = el<HTMLButtonElement>('button', attrs: {'data-route': '/users/profile', 'data-replace': ''});
      _root
        ..appendChild(link)
        ..appendChild(button);

      link.click();
      expect(router.match.value?.data, _Page.user);
      expect(router.match.value?.params, {'id': '99'});
      expect(router.location.value.query('tab'), 'info');

      final historyBefore = window.history.length;
      button.click();
      expect(router.match.value?.data, _Page.profile);
      expect(window.history.length, historyBefore);

      scope.dispose();
    });

    test('ignores modified clicks, target=_blank, download and external links', () {
      final router = makeRouter();
      final scope = Disposer()
        ..add(router.start())
        ..add(router.bindLinks(_root));

      // Prevent default in a bubble listener on _root so ignored links don't
      // actually navigate the test runner page away.
      var browserHandled = 0;
      scope.add(
        on(_root, 'click', (e) {
          if (!e.defaultPrevented) {
            browserHandled++;
            e.preventDefault();
          }
        }),
      );

      final normal = el<HTMLAnchorElement>('a', attrs: {'href': '/users/1', 'data-route': ''});
      final blank = el<HTMLAnchorElement>('a', attrs: {'href': '/users/2', 'data-route': '', 'target': '_blank'});
      final download = el<HTMLAnchorElement>('a', attrs: {'href': '/users/3', 'data-route': '', 'download': ''});
      final external = el<HTMLAnchorElement>('a', attrs: {'href': 'https://example.com/users/4', 'data-route': ''});
      _root
        ..appendChild(normal)
        ..appendChild(blank)
        ..appendChild(download)
        ..appendChild(external);

      normal
        ..dispatchEvent(MouseEvent('click', MouseEventInit(bubbles: true, cancelable: true, metaKey: true)))
        ..dispatchEvent(MouseEvent('click', MouseEventInit(bubbles: true, cancelable: true, ctrlKey: true)))
        ..dispatchEvent(MouseEvent('click', MouseEventInit(bubbles: true, cancelable: true, button: 1)));
      blank.click();
      download.click();
      external.click();

      expect(router.match.value?.data, _Page.home);
      expect(browserHandled, 6);

      scope.dispose();
    });
  });

  group('base path', () {
    test('strips base on read, prepends base on navigate and href', () {
      window.history.replaceState(null, '', '/app/users/7');
      final router = makeRouter(base: '/app');
      final scope = Disposer()
        ..add(router.start())
        ..add(router.bindLinks(_root));

      expect(router.match.value?.data, _Page.user);
      expect(router.match.value?.params, {'id': '7'});
      expect(router.href('/users/:id', params: {'id': '42'}), '/app/users/42');
      expect(router.href('/', query: {'q': 'hi'}), '/app?q=hi');

      router.navigate('/users/profile');
      expect(window.location.pathname, '/app/users/profile');
      expect(router.match.value?.data, _Page.profile);

      final link = el<HTMLAnchorElement>('a', attrs: {'href': router.href('/'), 'data-route': ''});
      _root.appendChild(link);
      link.click();
      expect(window.location.pathname, '/app');
      expect(router.match.value?.data, _Page.home);

      scope.dispose();
    });
  });
}

Future<void> _nextPopState() {
  final done = Completer<void>();
  late Dispose stop;
  stop = on(window, 'popstate', (_) {
    stop();
    if (!done.isCompleted) done.complete();
  });
  return done.future;
}
