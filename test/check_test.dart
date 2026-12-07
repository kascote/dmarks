import 'package:dmarks/src/core/check.dart';
import 'package:dmarks/src/fetch/fetch.dart';
import 'package:test/test.dart';

LinkCheck check(String url, {int? status = 200, FetchError? error, List<(int, String)> hops = const []}) =>
    LinkCheck.of(
      url,
      PageFetch(
        status: error == null ? status : null,
        error: error,
        redirects: [for (final (s, to) in hops) (status: s, to: Uri.parse(to))],
        title: 'T',
      ),
    );

void main() {
  group('outcome', () {
    test('by status', () {
      CheckOutcome of(int status) => check('https://a.example/', status: status).outcome;
      expect([200, 204, 404, 410, 500, 503, 401, 403, 429, 400, 300].map(of), [
        CheckOutcome.ok,
        CheckOutcome.ok,
        CheckOutcome.dead,
        CheckOutcome.dead,
        CheckOutcome.failing,
        CheckOutcome.failing,
        CheckOutcome.unknown,
        CheckOutcome.unknown,
        CheckOutcome.unknown,
        CheckOutcome.unknown,
        CheckOutcome.unknown,
      ]);
    });

    test('no answer is failing; only reaching no host is a network failure', () {
      final dns = check('https://a.example/', error: FetchError.dns);
      expect((dns.outcome, dns.isNetworkFailure, dns.error), (CheckOutcome.failing, true, 'DNS lookup failed'));
      final loop = check('https://a.example/', error: FetchError.tooManyRedirects);
      expect((loop.outcome, loop.isNetworkFailure), (CheckOutcome.failing, false));
      expect(check('https://a.example/', status: 503).isNetworkFailure, isFalse);
    });

    test('the title is kept only from a 2xx', () {
      expect(check('https://a.example/').title, 'T');
      expect(check('https://a.example/', status: 404).title, '');
    });
  });

  group('redirects', () {
    test('a chain of permanent redirects ending in 2xx is a suggestion, canonical', () {
      final c = check(
        'https://a.example/',
        hops: [(301, 'https://b.example/x?utm_source=1'), (308, 'https://C.example')],
      );
      expect((c.upgrade, c.redirect), (null, 'https://c.example/'));
    });

    test('a temporary redirect anywhere means no suggestion', () {
      for (final temp in [302, 303, 307]) {
        final c = check('https://a.example/', hops: [(301, 'https://b.example/'), (temp, 'https://c.example/')]);
        expect(c.redirect, isNull, reason: '$temp');
      }
    });

    test('a redirect to the same canonical URL is no suggestion', () {
      expect(check('https://a.example/', hops: [(301, 'https://a.example/?fbclid=x')]).redirect, isNull);
    });

    test('no suggestion when the chain does not end in 2xx', () {
      expect(check('https://a.example/', status: 404, hops: [(301, 'https://b.example/')]).redirect, isNull);
    });

    test('http to the same https is an upgrade, whatever its status', () {
      for (final status in [301, 302]) {
        final c = check('http://a.example/p?q=1', hops: [(status, 'https://a.example:443/p?q=1')]);
        expect((c.upgrade, c.redirect), ('https://a.example/p?q=1', null));
      }
    });

    test('after an upgrade, the rest of the chain is judged on its own', () {
      final c = check('http://a.example/', hops: [(302, 'https://a.example/'), (301, 'https://a.example/new')]);
      expect((c.upgrade, c.redirect), ('https://a.example/', 'https://a.example/new'));
      final temp = check('http://a.example/', hops: [(301, 'https://a.example/'), (302, 'https://a.example/x')]);
      expect((temp.upgrade, temp.redirect), ('https://a.example/', null));
    });

    test('http to https on another host or path is not an upgrade', () {
      final host = check('http://a.example/', hops: [(301, 'https://www.a.example/')]);
      expect((host.upgrade, host.redirect), (null, 'https://www.a.example/'));
      final path = check('http://a.example/', hops: [(302, 'https://a.example/login')]);
      expect((path.upgrade, path.redirect), (null, null));
    });
  });
}
