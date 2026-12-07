import 'dart:convert';
import 'dart:io';

import 'package:dmarks/src/import/chrome.dart';
import 'package:dmarks/src/import/firefox.dart';
import 'package:dmarks/src/import/html.dart';
import 'package:dmarks/src/import/import_file.dart';
import 'package:dmarks/src/import/pinboard.dart';
import 'package:test/test.dart';

String fixture(String name) => decodeImportFile(File('test/fixtures/import/$name').readAsBytesSync());

List<ImportEntry> parse(String name) {
  final text = fixture(name);
  return parseImportFile(text, detectFormat(text));
}

/// The parts of an entry a test compares (a list, so nested lists compare
/// by content).
List<Object?> brief(ImportEntry e) => [e.url, e.title, e.folders, e.tags, e.createdAt];

final Matcher throwsFileError = throwsA(isA<ImportFileError>());

void main() {
  group('detectFormat', () {
    test('tells every fixture apart by content', () {
      expect(detectFormat(fixture('firefox.json')), ImportFormat.firefox);
      expect(detectFormat(fixture('chrome-Bookmarks')), ImportFormat.chrome);
      expect(detectFormat(fixture('firefox.html')), ImportFormat.html);
      expect(detectFormat(fixture('pinboard.json')), ImportFormat.pinboard);
    });

    test('the doctype is case-insensitive and may follow whitespace', () {
      expect(detectFormat('\n  <!doctype netscape-bookmark-file-1>\n<DL></DL>'), ImportFormat.html);
    });

    test('anything else is an error that suggests --format', () {
      for (final text in ['', '<html><dl></dl></html>', '{"a": 1}', '"text"', '{broken']) {
        expect(
          () => detectFormat(text),
          throwsA(isA<ImportFileError>().having((e) => e.message, 'message', contains('--format'))),
          reason: text,
        );
      }
    });

    test('a byte-order mark is dropped and malformed UTF-8 replaced', () {
      expect(decodeImportFile([0xEF, 0xBB, 0xBF, 0x5B, 0x5D]), '[]');
      expect(decodeImportFile([0x61, 0xFF]), 'a�');
    });
  });

  group('Firefox JSON', () {
    test('reads bookmarks, folders, tags and microsecond dates; roots are not folders', () {
      expect(parse('firefox.json').map(brief), [
        [
          'https://dart.dev/',
          'Dart programming language',
          <String>[],
          ['Lang', 'google'],
          DateTime.utc(2020, 9, 13, 12, 26, 40, 123),
        ],
        [
          'https://github.com/features/actions?utm_source=newsletter',
          'GitHub Actions',
          ['Dev', 'CI/CD'],
          <String>[],
          DateTime.utc(2017, 7, 14, 2, 40),
        ],
        ['place:sort=8&maxResults=10', 'Most Visited', <String>[], <String>[], DateTime.utc(2020, 9, 13, 12, 26, 40)],
        ['https://example.com', 'Example', <String>[], <String>[], DateTime.utc(2020, 9, 13, 12, 26, 40)],
        [
          'https://b.example/',
          'B',
          ['Reading, later'],
          <String>[],
          null,
        ],
        ['javascript:void(0)', 'Save to dmarks', <String>[], <String>[], DateTime.utc(2020, 9, 13, 12, 26, 40)],
        ['http://', 'Broken', <String>[], <String>[], DateTime.utc(2020, 9, 13, 12, 26, 40)],
      ]);
    });

    test('older backups without typeCode are read by type', () {
      final entries = parseFirefox({
        'guid': 'root________',
        'type': 'text/x-moz-place-container',
        'children': [
          {
            'title': 'Old',
            'type': 'text/x-moz-place-container',
            'children': [
              {'title': 'A', 'type': 'text/x-moz-place', 'uri': 'https://a.example/'},
            ],
          },
        ],
      });
      expect(entries.map(brief), [
        [
          'https://a.example/',
          'A',
          ['Old'],
          <String>[],
          null,
        ],
      ]);
    });

    test('a bookmark without uri or title is kept with empty text', () {
      final entries = parseFirefox({
        'typeCode': 2,
        'children': [
          {'typeCode': 1, 'title': null},
        ],
      });
      expect(entries.map(brief), [
        ['', '', <String>[], <String>[], null],
      ]);
    });

    test('a structure that is not a backup is an error', () {
      expect(() => parseFirefox([]), throwsFileError);
      expect(() => parseFirefox({'typeCode': 1}), throwsFileError);
      expect(() => parseFirefox({'typeCode': 2, 'children': 'x'}), throwsFileError);
      expect(
        () => parseFirefox({
          'typeCode': 2,
          'children': [1],
        }),
        throwsFileError,
      );
      expect(() => parseImportFile('{broken', ImportFormat.firefox), throwsFileError);
    });
  });

  group('Chrome Bookmarks', () {
    test('reads every root without naming it; dates are microseconds since 1601', () {
      final added = DateTime.utc(2020, 9, 12, 16);
      expect(parse('chrome-Bookmarks').map(brief), [
        ['https://dart.dev/', 'Dart', <String>[], <String>[], added],
        [
          'https://pub.dev/',
          'pub.dev',
          ['Dev'],
          <String>[],
          null,
        ],
        ['https://example.com/a', 'Example A', <String>[], <String>[], added],
      ]);
    });

    test('a structure that is not a Bookmarks file is an error', () {
      expect(() => parseChrome({'version': 1}), throwsFileError);
      expect(() => parseChrome({'roots': <Object?>[]}), throwsFileError);
      expect(
        () => parseChrome({
          'roots': {
            'other': {'type': 'folder', 'children': 'x'},
          },
        }),
        throwsFileError,
      );
    });
  });

  group('Netscape HTML', () {
    test('reads bookmarks, folders, TAGS, <DD> descriptions and second dates; roots are not folders', () {
      final entries = parse('firefox.html');
      expect(entries.map(brief), [
        [
          'https://dart.dev/',
          'Dart & Flutter',
          <String>[],
          ['Lang', 'google'],
          DateTime.utc(2020, 9, 13, 12, 26, 40),
        ],
        [
          'https://github.com/features/actions',
          'GitHub Actions',
          ['Dev', 'CI/CD'],
          <String>[],
          DateTime.utc(2017, 7, 14, 2, 40),
        ],
        ['place:sort=8&maxResults=10', 'Most Visited', <String>[], <String>[], DateTime.utc(2020, 9, 13, 12, 26, 40)],
        ['https://example.com', 'Example', <String>[], <String>[], DateTime.utc(2020, 9, 13, 12, 26, 40)],
        ['https://nodate.example/', 'No date', <String>[], <String>[], null],
        ['javascript:void(0)', 'Save to dmarks', <String>[], <String>[], DateTime.utc(2020, 9, 13, 12, 26, 40)],
        ['', 'No href', <String>[], <String>[], DateTime.utc(2020, 9, 13, 12, 26, 40)],
      ]);
      expect(entries.first.description, 'The Dart language');
      expect(entries.skip(1).map((e) => e.description), everyElement(''));
    });

    test("Chrome's export: the bookmarks bar is a root, other folders are tags", () {
      const text = '''
<!DOCTYPE NETSCAPE-Bookmark-file-1>
<TITLE>Bookmarks</TITLE>
<H1>Bookmarks</H1>
<DL><p>
    <DT><H3 ADD_DATE="1600000000" LAST_MODIFIED="0" PERSONAL_TOOLBAR_FOLDER="true">Bookmarks bar</H3>
    <DL><p>
        <DT><H3 ADD_DATE="1600000000">Dev</H3>
        <DL><p>
            <DT><A HREF="https://pub.dev/" ADD_DATE="1600000000" ICON="data:image/png;base64,AAAA">pub.dev</A>
        </DL><p>
    </DL><p>
    <DT><A HREF="https://example.com/a" ADD_DATE="bad">Example A</A>
</DL><p>
''';
      expect(parseImportFile(text, ImportFormat.html).map(brief), [
        [
          'https://pub.dev/',
          'pub.dev',
          ['Dev'],
          <String>[],
          DateTime.utc(2020, 9, 13, 12, 26, 40),
        ],
        ['https://example.com/a', 'Example A', <String>[], <String>[], null],
      ]);
    });

    test('a folder list after an explicit </DT> is still the folder', () {
      const text = '<DL><DT><H3>F</H3></DT><DL><DT><A HREF="https://a.example/">A</A></DL></DL>';
      expect(parseNetscapeHtml(text).map((e) => [e.url, e.folders]), [
        [
          'https://a.example/',
          ['F'],
        ],
      ]);
    });

    test('a folder name with a slash stays one name', () {
      const text = '<DL><DT><H3>CI/CD</H3><DL><DT><A HREF="https://a.example/">A</A></DL></DL>';
      expect(parseNetscapeHtml(text).single.folders, ['CI/CD']);
    });

    test('an empty list has no entries; no list at all is an error', () {
      expect(parseNetscapeHtml('<!DOCTYPE NETSCAPE-Bookmark-file-1><DL><p></DL>'), isEmpty);
      expect(() => parseNetscapeHtml('Invalid HTML'), throwsFileError);
    });
  });

  group('Pinboard JSON', () {
    test('reads title, description, space-separated tags, ISO dates and toread', () {
      final entries = parse('pinboard.json');
      expect(entries.map(brief), [
        [
          'https://dart.dev/',
          'Dart',
          <String>[],
          ['lang', 'google'],
          DateTime.utc(2020, 9, 13, 12, 26, 40),
        ],
        ['https://example.com/', 'Example', <String>[], <String>[], null],
      ]);
      expect(entries.map((e) => (e.description, e.toRead)), [('The Dart language', true), ('', false)]);
    });

    test('a structure that is not an export is an error', () {
      expect(() => parsePinboard({'href': 'x'}), throwsFileError);
      expect(() => parsePinboard(['x']), throwsFileError);
      expect(() => parseImportFile(jsonEncode({}), ImportFormat.pinboard), throwsFileError);
    });
  });
}
