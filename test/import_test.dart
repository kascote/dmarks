import 'dart:io';

import 'package:dmarks/src/core/bookmarks.dart';
import 'package:dmarks/src/db/database.dart';
import 'package:dmarks/src/db/store.dart';
import 'package:dmarks/src/import/import_file.dart';
import 'package:dmarks/src/import/summary.dart';
import 'package:model/model.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

void main() {
  late Database db;
  late Bookmarks marks;
  late DateTime now;

  setUp(() {
    db = openMemoryDatabase();
    now = DateTime.utc(2026, 12, 7);
    marks = Bookmarks(Store(db, clock: () => now = now.add(const Duration(seconds: 1))));
  });
  tearDown(() => db.close());

  List<ImportOutcome> outcomesOf(ImportSummary s) => [for (final o in ImportOutcome.values) ...List.filled(s[o], o)];

  ImportSummary importFixture(String name, {List<String> tags = const []}) {
    final text = decodeImportFile(File('test/fixtures/import/$name').readAsBytesSync());
    return marks.import(parseImportFile(text, detectFormat(text)), tags: tags);
  }

  Bookmark byUrl(String url) => marks.findByUrl(url)!;

  group('every fixture', () {
    for (final name in ['firefox.json', 'chrome-Bookmarks', 'firefox.html', 'pinboard.json']) {
      test('$name: a second import adds nothing and changes nothing', () {
        final first = importFixture(name);
        expect(first[ImportOutcome.added], greaterThan(0));
        final second = importFixture(name);
        expect(second[ImportOutcome.added], 0);
        expect(second[ImportOutcome.merged], 0);
        expect(second.total, first.total);
      });
    }
  });

  test('Firefox: folders and tags become normalized tags; roots, schemes and bad URLs are not imported', () {
    final s = importFixture('firefox.json');
    expect(
      [for (final o in ImportOutcome.values) s[o]],
      [4, 0, 0, 0, 2, 1], // added, merged, unchanged, deleted, scheme, invalid
    );
    expect(s.invalidUrls, ['Invalid URL "http://": no host']);
    expect(s.droppedTags, ['Reading, later']);

    final dart = byUrl('https://dart.dev/');
    expect(
      [dart.title, dart.tags],
      [
        'Dart programming language',
        ['google', 'lang'],
      ],
    );
    expect(dart.createdAt, DateTime.utc(2020, 9, 13, 12, 26, 40, 123));
    final actions = byUrl('https://github.com/features/actions');
    expect(actions.tags, ['ci/cd', 'dev']);
    expect(byUrl('https://b.example/').tags, isEmpty);
    expect(byUrl('https://b.example/').createdAt.isAfter(DateTime.utc(2026)), isTrue);
    expect(marks.tags().map((t) => t.name), ['ci/cd', 'dev', 'google', 'lang']);
  });

  test('Pinboard: description, tags and to-read come through', () {
    importFixture('pinboard.json');
    final dart = byUrl('https://dart.dev/');
    expect(
      [dart.description, dart.tags, dart.toRead],
      [
        'The Dart language',
        ['google', 'lang'],
        true,
      ],
    );
    expect(byUrl('https://example.com/').toRead, isFalse);
  });

  group('merge', () {
    ImportSummary importOne(ImportEntry entry, {List<String> tags = const []}) => marks.import([entry], tags: tags);

    test('only adds: missing tags, an empty title or description, an earlier date', () {
      final old = marks.add(
        NewBookmark(
          url: 'https://a.example/',
          title: 'Mine',
          tags: ['kept'],
          favorite: true,
          createdAt: DateTime.utc(2021),
        ),
      );
      final s = importOne(
        ImportEntry(
          url: 'https://A.example?utm_source=x',
          title: 'Theirs',
          description: ' From the browser ',
          folders: ['Dev'],
          tags: ['Kept'],
          createdAt: DateTime.utc(2020),
          toRead: true,
        ),
      );
      expect(outcomesOf(s), [ImportOutcome.merged]);
      final b = marks.get(old.id);
      expect(
        [b.title, b.description, b.tags],
        [
          'Mine',
          'From the browser',
          ['dev', 'kept'],
        ],
      );
      expect((b.createdAt, b.toRead, b.favorite), (DateTime.utc(2020), false, true));
      expect(b.updatedAt.isAfter(old.updatedAt), isTrue);
    });

    test('a later date or nothing new is unchanged, and updated_at stays', () {
      final old = marks.add(
        NewBookmark(url: 'https://a.example/', title: 'Mine', tags: ['t'], createdAt: DateTime.utc(2020)),
      );
      final s = importOne(
        ImportEntry(url: 'https://a.example/', title: 'Theirs', tags: ['T'], createdAt: DateTime.utc(2024)),
      );
      expect(outcomesOf(s), [ImportOutcome.unchanged]);
      final b = marks.get(old.id);
      expect((b.title, b.createdAt, b.updatedAt), ('Mine', DateTime.utc(2020), old.updatedAt));
    });

    test('a bookmark in the trash is left untouched', () {
      final old = marks.add(const NewBookmark(url: 'https://a.example/'));
      final deleted = marks.delete(old.id);
      final s = importOne(const ImportEntry(url: 'https://a.example/', title: 'T', folders: ['Dev']));
      expect(outcomesOf(s), [ImportOutcome.skippedDeleted]);
      final b = marks.get(old.id);
      expect([b.title, b.tags, b.updatedAt, b.isDeleted], ['', <String>[], deleted.updatedAt, true]);
    });

    test('a purged bookmark comes back as new', () {
      final old = marks.add(const NewBookmark(url: 'https://a.example/'));
      marks.purge(old.id);
      expect(outcomesOf(importOne(const ImportEntry(url: 'https://a.example/'))), [ImportOutcome.added]);
    });

    test('the same URL twice in one file: added, then merged with the second folder', () {
      final s = marks.import(const [
        ImportEntry(url: 'https://a.example/', folders: ['One']),
        ImportEntry(url: 'https://a.example', folders: ['Two']),
      ]);
      expect(outcomesOf(s), [ImportOutcome.added, ImportOutcome.merged]);
      expect(byUrl('https://a.example/').tags, ['one', 'two']);
    });
  });

  group('--tag', () {
    test('is added to new and existing bookmarks', () {
      marks.add(const NewBookmark(url: 'https://a.example/'));
      final s = marks.import(
        const [ImportEntry(url: 'https://a.example/'), ImportEntry(url: 'https://b.example/')],
        tags: [' From Firefox '],
      );
      expect(outcomesOf(s), [ImportOutcome.added, ImportOutcome.merged]);
      expect(byUrl('https://a.example/').tags, ['from firefox']);
      expect(byUrl('https://b.example/').tags, ['from firefox']);
    });

    test('an invalid one is an error before anything is written', () {
      expect(
        () => marks.import(const [ImportEntry(url: 'https://a.example/')], tags: ['a,b']),
        throwsA(isA<InvalidTag>()),
      );
      expect(marks.query(const BookmarkQuery()).total, 0);
    });
  });

  test('only the first invalid URLs are listed; all are counted', () {
    final s = marks.import([for (var i = 0; i < 8; i++) ImportEntry(url: 'not a url $i')]);
    expect(s[ImportOutcome.invalid], 8);
    expect(s.invalidUrls, hasLength(ImportSummary.invalidSamples));
    expect(s.invalidUrls.first, contains('not a url 0'));
  });

  test('an error midway rolls the whole import back', () {
    Iterable<ImportEntry> entries() sync* {
      yield const ImportEntry(url: 'https://a.example/');
      throw const ImportFileError('broken');
    }

    expect(() => marks.import(entries()), throwsA(isA<ImportFileError>()));
    expect(marks.query(const BookmarkQuery()).total, 0);
  });
}
