import 'package:model/model.dart';
import 'package:test/test.dart';

void main() {
  group('canonicalUrl', () {
    void same(String input, String expected) => expect(canonicalUrl(input), expected, reason: input);

    group('tracking parameters', () {
      test(
        'removes them and keeps the rest',
        () => same('https://example.com/?utm_source=google&id=123', 'https://example.com/?id=123'),
      );

      test('removes every utm_* and the known click ids', () {
        same(
          'https://example.com/?utm_source=a&utm_medium=b&utm_whatever=c&fbclid=1&gclid=2&msclkid=3&mc_cid=4&_ga=5',
          'https://example.com/',
        );
      });

      test('compares names case-insensitively', () {
        same('https://example.com/?UTM_SOURCE=google&fbCLID=123&ID=456', 'https://example.com/?ID=456');
      });

      test('keeps generic names that real sites use', () {
        same(
          'https://example.com/?ref=main&source=x&z=1&coupon=a',
          'https://example.com/?ref=main&source=x&z=1&coupon=a',
        );
      });

      test('keeps order and repeated parameters', () {
        same('https://example.com/?id=1&utm_source=google&id=2&a=0', 'https://example.com/?id=1&id=2&a=0');
      });

      test('keeps empty values and encoding as written', () {
        same('https://example.com/?utm_source=&id=&valid=true', 'https://example.com/?id=&valid=true');
        same(
          'https://example.com/?name=John+Doe&utm_source=email&q=test%20query',
          'https://example.com/?name=John+Doe&q=test%20query',
        );
      });

      test(
        'recognizes an encoded tracking name',
        () => same('https://example.com/?utm%5Fsource=x&a=1', 'https://example.com/?a=1'),
      );

      test('drops an empty query and empty parameters', () {
        same('https://example.com/x?', 'https://example.com/x');
        same('https://example.com/x?utm_source=a', 'https://example.com/x');
        same('https://example.com/x?a=1&&b=2&', 'https://example.com/x?a=1&b=2');
      });

      test('leaves a ? inside the fragment alone', () {
        same('https://example.com/?utm_source=g#/route?x=1', 'https://example.com/#/route?x=1');
      });
    });

    group('scheme, host and port', () {
      test(
        'lowercases scheme and host, not the path',
        () => same('HTTPS://Example.COM/Path', 'https://example.com/Path'),
      );

      test('drops the default port and keeps others', () {
        same('http://example.com:80/a', 'http://example.com/a');
        same('https://example.com:443/a', 'https://example.com/a');
        same('https://example.com:8080/a', 'https://example.com:8080/a');
        same('http://example.com:443/a', 'http://example.com:443/a');
      });

      test('keeps http/https and www distinct', () {
        expect(canonicalUrl('http://example.com'), isNot(canonicalUrl('https://example.com')));
        expect(canonicalUrl('https://www.example.com'), isNot(canonicalUrl('https://example.com')));
      });

      test('stores an internationalized host as punycode', () {
        same('https://Bücher.example/a', 'https://xn--bcher-kva.example/a');
        same('https://xn--bcher-kva.example/a', 'https://xn--bcher-kva.example/a');
        same('https://ドメイン名例.jp/', 'https://xn--eckwd4c7cu47r2wf.jp/');
      });

      test('keeps IPv6 hosts and user info', () {
        same('http://[::1]:8080', 'http://[::1]:8080/');
        same('https://user@example.com/', 'https://user@example.com/');
      });
    });

    group('path and fragment', () {
      test('an empty path becomes /', () => same('https://example.com', 'https://example.com/'));

      test('other trailing slashes stay', () {
        expect(canonicalUrl('https://example.com/a/'), isNot(canonicalUrl('https://example.com/a')));
      });

      test('encodes spaces and resolves dot segments', () {
        same('https://example.com/path with spaces', 'https://example.com/path%20with%20spaces');
        same('https://example.com/a/../b', 'https://example.com/b');
      });

      test('keeps the fragment, drops an empty one', () {
        same('https://example.com/?utm_source=google#section1', 'https://example.com/#section1');
        same('https://example.com/page#', 'https://example.com/page');
        expect(canonicalUrl('https://example.com/page#a'), isNot(canonicalUrl('https://example.com/page#b')));
      });

      test('trims surrounding whitespace', () => same('  https://example.com/a \n', 'https://example.com/a'));

      test('is idempotent', () {
        for (final url in ['https://Bücher.example:443?b=1&utm_source=x#f', 'http://[::1]:8080/a%20b?x=%7e']) {
          final once = canonicalUrl(url);
          expect(canonicalUrl(once), once);
        }
      });
    });

    group('rejects', () {
      test('other schemes', () {
        for (final url in ['file:///etc/hosts', 'mailto:a@b.c', 'javascript:alert(1)', 'ftp://example.com/']) {
          expect(() => canonicalUrl(url), throwsA(isA<UnsupportedScheme>()), reason: url);
        }
      });

      test('text that is not an absolute URL with a host', () {
        for (final url in [
          '',
          'example.com',
          '/path',
          'https://',
          'http:///a',
          'https://[zz]/',
          'https://a.com:99999/',
          'https://a b.com/',
        ]) {
          expect(() => canonicalUrl(url), throwsA(isA<InvalidUrl>()), reason: url);
        }
      });
    });
  });

  group('displayHost', () {
    test('keeps the host alone, without www', () {
      expect(displayHost('https://www.example.com/a/b?c=1'), 'example.com');
      expect(displayHost('http://example.com:8080/a'), 'example.com');
      expect(displayHost('https://blog.example.com/'), 'blog.example.com');
    });

    test('decodes punycode and leaves non-URLs alone', () {
      expect(displayHost('https://xn--bcher-kva.example/x'), 'bücher.example');
      expect(displayHost('not a url'), 'not a url');
    });
  });

  group('displayUrl', () {
    test('drops the scheme and a lone slash', () {
      expect(displayUrl('https://example.com/'), 'example.com');
      expect(displayUrl('http://example.com:8080/a/b?c=1#d'), 'example.com:8080/a/b?c=1#d');
    });

    test('decodes punycode hosts', () {
      expect(displayUrl('https://xn--bcher-kva.example/x'), 'bücher.example/x');
      expect(displayUrl(canonicalUrl('https://münchen.de/')), 'münchen.de');
    });

    test('leaves bad punycode and non-URLs alone', () {
      expect(displayUrl('https://xn--!!.example/'), 'xn--!!.example');
      expect(displayUrl('not a url'), 'not a url');
    });
  });
}
