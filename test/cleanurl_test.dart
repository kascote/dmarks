import 'package:dmarks/src/shared/clean.dart';
import 'package:test/test.dart';

void main() {
  group('cleanUrl - Basic Functionality', () {
    test('removes common tracking parameters', () {
      final cleaned = cleanUrl(uri: Uri.parse('https://example.com?utm_source=google&id=123'));
      expect(cleaned.toString(), 'https://example.com?id=123');
    });

    test('preserves non-tracking parameters', () {
      final cleaned = cleanUrl(
        uri: Uri.parse('https://example.com?page=1&sort=desc&filter=active'),
      );
      expect(cleaned.toString(), 'https://example.com?page=1&sort=desc&filter=active');
    });

    test('handles multiple tracking parameters', () {
      final cleaned = cleanUrl(
        uri: Uri.parse('https://example.com?utm_source=google&fbclid=123&_ga=456&id=789'),
      );
      expect(cleaned.toString(), 'https://example.com?id=789');
    });
  });

  group('cleanUrl - Parameter Patterns', () {
    test('removes all utm_* parameters', () {
      final cleaned = cleanUrl(
        uri: Uri.parse('https://example.com?utm_source=google&utm_medium=email&'
            'utm_campaign=spring&utm_content=banner&utm_term=sale'),
      );
      expect(cleaned.toString(), 'https://example.com');
    });

    test('removes all pk_* parameters', () {
      final cleaned = cleanUrl(
        uri: Uri.parse('https://example.com?pk_source=site&pk_medium=link&valid=true'),
      );
      expect(cleaned.toString(), 'https://example.com?valid=true');
    });

    test('handles case-insensitive parameter names', () {
      final cleaned = cleanUrl(
        uri: Uri.parse('https://example.com?UTM_SOURCE=google&fbCLID=123&ID=456'),
      );
      expect(cleaned.toString(), 'https://example.com?ID=456');
    });
  });

  group('cleanUrl - URL Components', () {
    test('preserves URL path', () {
      final cleaned = cleanUrl(
        uri: Uri.parse('https://example.com/path/to/page?utm_source=google'),
      );
      expect(cleaned.toString(), 'https://example.com/path/to/page');
    });

    test('preserves URL fragments', () {
      final cleaned = cleanUrl(
        uri: Uri.parse('https://example.com?utm_source=google#section1'),
      );
      expect(cleaned.toString(), 'https://example.com#section1');
    });

    test('preserves URL port number', () {
      final cleaned = cleanUrl(
        uri: Uri.parse('https://example.com:8080?utm_source=google'),
      );
      expect(cleaned.toString(), 'https://example.com:8080');
    });
  });

  group('cleanUrl - Custom Parameters', () {
    test('removes additional custom parameters', () {
      final cleaned = cleanUrl(
        uri: Uri.parse('https://example.com?custom_track=123&id=456'),
        additionalParams: {'custom_track'},
      );
      expect(cleaned.toString(), 'https://example.com?id=456');
    });

    test('keeps specified parameters even if they match tracking patterns', () {
      final cleaned = cleanUrl(
        uri: Uri.parse('https://example.com?utm_source=google&utm_id=123'),
        keepParams: {'utm_id'},
      );
      expect(cleaned.toString(), 'https://example.com?utm_id=123');
    });

    test('handles both additional and keep parameters', () {
      final cleaned = cleanUrl(
        uri: Uri.parse('https://example.com?custom=123&utm_source=google&special=456'),
        additionalParams: {'custom'},
        keepParams: {'utm_source'},
      );
      expect(cleaned.toString(), 'https://example.com?utm_source=google&special=456');
    });
  });

  group('cleanUrl - Edge Cases', () {
    test('handles URL without query parameters', () {
      final cleaned = cleanUrl(uri: Uri.parse('https://example.com'));
      expect(cleaned.toString(), 'https://example.com');
    });

    test('handles empty query parameters', () {
      final cleaned = cleanUrl(uri: Uri.parse('https://example.com?'));
      expect(cleaned.toString(), 'https://example.com');
    });

    test('handles URL with only tracking parameters', () {
      final cleaned = cleanUrl(
        uri: Uri.parse('https://example.com?utm_source=google&fbclid=123'),
      );
      expect(cleaned.toString(), 'https://example.com');
    });

    test('handles malformed URL with spaces', () {
      final cleaned = cleanUrl(
        uri: Uri.parse('https://example.com/path with spaces?utm_source=google'),
      );
      expect(cleaned.toString(), 'https://example.com/path%20with%20spaces');
    });

    test('handles URL with repeated parameters', () {
      final cleaned = cleanUrl(
        uri: Uri.parse('https://example.com?id=1&utm_source=google&id=2'),
      );
      expect(cleaned.toString(), 'https://example.com?id=2');
    });

    test('handles URL with empty parameter values', () {
      final cleaned = cleanUrl(
        uri: Uri.parse('https://example.com?utm_source=&id=&valid=true'),
      );
      expect(cleaned.toString(), 'https://example.com?id&valid=true');
    });

    test('handles URL with special characters in parameters', () {
      final cleaned = cleanUrl(
        uri: Uri.parse('https://example.com?name=John+Doe&utm_source=email&q=test%20query'),
      );
      expect(cleaned.toString(), 'https://example.com?name=John+Doe&q=test+query');
    });
  });
}
