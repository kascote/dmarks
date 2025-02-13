import 'package:dmarks/src/importers/html.dart';
import 'package:dmarks/src/importers/import.dart';
import 'package:test/test.dart';

void main() {
  group('ChromeParser', () {
    late HtmlParser parser;

    setUp(() {
      parser = HtmlParser();
    });

    test('should parse empty bookmarks', () {
      const html = '''
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
        <TITLE>Bookmarks</TITLE>
        <H1>Bookmarks</H1>
        <DL><p></DL>
      ''';

      final bookmarks = parser.parseHtml(html).toList();
      expect(bookmarks, isEmpty);
    });

    test('should parse single bookmark', () {
      const html = '''
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
        <TITLE>Bookmarks</TITLE>
        <H1>Bookmarks</H1>
        <DL><p>
          <DT><A HREF="https://example.com" ADD_DATE="1234567890">Example</A>
        </DL>
      ''';

      final bookmarks = parser.parseHtml(html).toList();
      expect(bookmarks.length, equals(1));
      expect(bookmarks.first.uri, equals('https://example.com'));
      expect(bookmarks.first.title, equals('Example'));
      expect(bookmarks.first.dateAdded, equals('1234567890'));
      expect(bookmarks.first.folder, isEmpty);
    });

    test('should parse nested folders', () {
      const html = '''
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
        <TITLE>Bookmarks</TITLE>
        <H1>Bookmarks</H1>
        <DL><p>
          <DT><H3>Folder1</H3>
          <DL><p>
            <DT><H3>Folder2</H3>
            <DL><p>
              <DT><A HREF="https://example.com" ADD_DATE="1234567890">Example</A>
            </DL>
          </DL>
        </DL>
      ''';

      final bookmarks = parser.parseHtml(html).toList();
      expect(bookmarks.length, equals(1));
      expect(bookmarks.first.folder, equals('Folder1/Folder2'));
      expect(bookmarks.first.uri, equals('https://example.com'));
    });

    test('should ignore invalid URIs', () {
      const html = '''
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
        <TITLE>Bookmarks</TITLE>
        <H1>Bookmarks</H1>
        <DL><p>
          <DT><A HREF="ftp://example.com">Invalid</A>
          <DT><A HREF="https://valid.com">Valid</A>
        </DL>
      ''';

      final bookmarks = parser.parseHtml(html).toList();
      expect(bookmarks.length, equals(1));
      expect(bookmarks.first.uri, equals('https://valid.com'));
    });

    test('should throw JsonStructureException for invalid HTML', () {
      const html = 'Invalid HTML';

      expect(
        () => parser.parseHtml(html).toList(),
        throwsA(isA<JsonStructureException>()),
      );
    });

    test('should handle empty folders', () {
      const html = '''
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
        <TITLE>Bookmarks</TITLE>
        <H1>Bookmarks</H1>
        <DL><p>
          <DT><H3>EmptyFolder</H3>
          <DL><p></DL>
          <DT><A HREF="https://example.com">Example</A>
        </DL>
      ''';

      final bookmarks = parser.parseHtml(html).toList();
      expect(bookmarks.length, equals(1));
      expect(bookmarks.first.folder, isEmpty);
      expect(bookmarks.first.uri, equals('https://example.com'));
    });
  });
}
