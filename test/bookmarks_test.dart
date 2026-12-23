import 'package:dmarks/src/core/bookmarks.dart';
import 'package:dmarks/src/db/database.dart';
import 'package:dmarks/src/db/store.dart';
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
    // Every reading of the clock is one second later.
    marks = Bookmarks(Store(db, clock: () => now = now.add(const Duration(seconds: 1))));
  });
  tearDown(() => db.close());

  Bookmark add(String url, {String title = '', List<String> tags = const [], bool toRead = false}) =>
      marks.add(NewBookmark(url: url, title: title, tags: tags, toRead: toRead));

  group('add', () {
    test('stores the canonical URL, normalized tags and both dates', () {
      final b = marks.add(
        NewBookmark(
          url: 'HTTPS://Example.com?utm_source=x',
          title: '  Example ',
          tags: ['Dart', ' dart ', 'Web  Dev'],
          favorite: true,
          createdAt: DateTime.utc(2020),
        ),
      );
      expect(b.url, 'https://example.com/');
      expect(b.title, 'Example');
      expect(b.tags, ['dart', 'web dev']);
      expect((b.favorite, b.toRead, b.isDeleted, b.isInvalid), (true, false, false, false));
      expect(b.createdAt, DateTime.utc(2020));
      expect(b.updatedAt.isAfter(b.createdAt), isTrue);
      expect(marks.get(b.id).toJson(), b.toJson());
    });

    test('created defaults to now', () {
      final b = add('https://a.example/');
      expect(b.createdAt, b.updatedAt);
    });

    test('the same URL in another form is BookmarkExists, deleted or not', () {
      final b = add('https://a.example/');
      expect(
        () => add('https://A.example?fbclid=1'),
        throwsA(isA<BookmarkExists>().having((e) => (e.id, e.deleted), 'id, deleted', (b.id, false))),
      );
      marks.delete(b.id);
      expect(() => add('https://a.example'), throwsA(isA<BookmarkExists>().having((e) => e.deleted, 'deleted', true)));
    });

    test('bad URLs and tags are rejected and nothing is stored', () {
      expect(() => add('notaurl'), throwsA(isA<InvalidUrl>()));
      expect(() => add('ftp://a.example/'), throwsA(isA<UnsupportedScheme>()));
      expect(() => add('https://a.example/', tags: ['ok', 'a,b']), throwsA(isA<InvalidTag>()));
      expect(marks.query(const BookmarkQuery()).total, 0);
      expect(marks.tags(), isEmpty);
    });

    test('purged ids are never reused', () {
      final a = add('https://a.example/');
      marks.purge(a.id);
      expect(add('https://a.example/').id.value, greaterThan(a.id.value));
    });

    test('findByUrl canonicalizes its argument', () {
      final b = add('https://a.example/x');
      expect(marks.findByUrl('HTTPS://A.EXAMPLE/x?utm_campaign=1')?.id, b.id);
      expect(marks.findByUrl('https://a.example/y'), isNull);
    });
  });

  group('update', () {
    test('changes only the given fields and moves updated_at', () {
      final b = add('https://a.example/', title: 'Old');
      final u = marks.update(b.id, const BookmarkPatch(description: ' New description ', toRead: true));
      expect((u.title, u.description, u.toRead), ('Old', 'New description', true));
      expect(u.updatedAt.isAfter(b.updatedAt), isTrue);
    });

    test('a patch that changes nothing writes nothing', () {
      final b = add('https://a.example/', title: 'Same');
      final u = marks.update(b.id, const BookmarkPatch(title: 'Same', url: 'https://A.example'));
      expect(u.updatedAt, b.updatedAt);
    });

    test('a new URL is canonicalized and clears the last check', () {
      final b = add('https://a.example/');
      db.execute(
        'UPDATE bookmarks SET checked_at = 1, check_status = 404, invalid_at = 1, check_failures = 3, '
        "redirect_url = 'https://c.example/' WHERE id = ?",
        [b.id.value],
      );
      final u = marks.update(b.id, const BookmarkPatch(url: 'https://B.example?utm_medium=x'));
      expect(u.url, 'https://b.example/');
      expect((u.checkedAt, u.checkStatus, u.invalidAt, u.checkFailures, u.redirectUrl), (null, null, null, 0, null));
    });

    test('a URL another bookmark has is BookmarkExists, never a merge', () {
      final a = add('https://a.example/');
      final b = add('https://b.example/');
      expect(
        () => marks.update(b.id, const BookmarkPatch(url: 'https://a.example')),
        throwsA(isA<BookmarkExists>().having((e) => e.id, 'id', a.id)),
      );
      expect(marks.get(b.id).url, 'https://b.example/');
    });

    test('an unknown id is BookmarkNotFound', () {
      expect(
        () => marks.update(const BookmarkId(99), const BookmarkPatch(title: 'x')),
        throwsA(isA<BookmarkNotFound>()),
      );
      expect(() => marks.get(const BookmarkId(99)), throwsA(isA<BookmarkNotFound>()));
    });
  });

  group('trash', () {
    test('delete and restore set and clear deleted_at, idempotently', () {
      final b = add('https://a.example/', tags: ['t']);
      final d = marks.delete(b.id);
      expect(d.isDeleted, isTrue);
      expect(marks.delete(b.id).deletedAt, d.deletedAt);
      final r = marks.restore(b.id);
      expect(r.isDeleted, isFalse);
      expect(r.tags, ['t']);
    });

    test('purge removes the row, its links and tags left unused', () {
      final a = add('https://a.example/', tags: ['shared', 'only-a']);
      add('https://b.example/', tags: ['shared']);
      marks.purge(a.id);
      expect(() => marks.get(a.id), throwsA(isA<BookmarkNotFound>()));
      expect(marks.tags().map((t) => t.name), ['shared']);
      expect(() => marks.purge(a.id), throwsA(isA<BookmarkNotFound>()));
    });
  });

  group('tags', () {
    test('add and remove on a bookmark, updated_at moves only on a change', () {
      final b = add('https://a.example/', tags: ['a']);
      final same = marks.addTags(b.id, ['A ']);
      expect(same.updatedAt, b.updatedAt);
      final more = marks.addTags(b.id, ['b', 'c']);
      expect(more.tags, ['a', 'b', 'c']);
      expect(more.updatedAt.isAfter(b.updatedAt), isTrue);
      final less = marks.removeTags(b.id, ['C', 'missing']);
      expect(less.tags, ['a', 'b']);
      expect(marks.removeTags(b.id, ['missing']).updatedAt, less.updatedAt);
    });

    test('a tag no bookmark carries any more disappears', () {
      final b = add('https://a.example/', tags: ['a', 'b']);
      marks.removeTags(b.id, ['b']);
      expect(marks.tags().map((t) => t.name), ['a']);
    });

    test('tags() counts active bookmarks only', () {
      final a = add('https://a.example/', tags: ['x', 'y']);
      add('https://b.example/', tags: ['x']);
      marks.delete(a.id);
      expect([for (final t in marks.tags()) (t.name, t.count)], [('x', 1), ('y', 0)]);
      expect([for (final t in marks.tags()) t.oftenWith], [isEmpty, isEmpty], reason: 'a trashed bookmark shares none');
      expect([for (final t in marks.tags()) t.lastUsed != null], [true, false]);
    });

    test('tagsOf counts the tags among the bookmarks a query matches', () {
      add('https://a.example/', tags: ['x', 'a', 'b']);
      add('https://b.example/', tags: ['x', 'b']);
      add('https://c.example/', tags: ['b']);
      final d = add('https://d.example/', tags: ['x', 'z']);
      marks.delete(d.id);
      List<(String, int)> counts(BookmarkQuery q) => [for (final t in marks.tagsOf(q)) (t.name, t.count)];
      expect(counts(const BookmarkQuery()), [('b', 3), ('x', 2), ('a', 1)]);
      expect(counts(const BookmarkQuery(tags: ['X'], tagMatch: TagMatch.all)), [('b', 2), ('x', 2), ('a', 1)]);
      expect(counts(const BookmarkQuery(tags: ['x', 'a'], tagMatch: TagMatch.all, limit: 1)), [
        ('a', 1),
        ('b', 1),
        ('x', 1),
      ]);
      expect(counts(const BookmarkQuery(state: BookmarkState.deleted)), [('x', 1), ('z', 1)]);
    });

    test('bulk changes the bookmarks with ids, or all a query matches, all or none', () {
      final a = add('https://a.example/', tags: ['x', 'old']);
      final b = add('https://b.example/', tags: ['x']);
      final c = add('https://c.example/', tags: ['y']);
      final changed = marks.bulk(
        BulkEdit.ids([a.id, b.id], const BulkChange(addTags: [' New '], removeTags: ['OLD'], favorite: true)),
      );
      expect(changed, [a.id, b.id]);
      expect(
        [marks.get(a.id).tags, marks.get(b.id).tags],
        [
          ['new', 'x'],
          ['new', 'x'],
        ],
      );
      expect([marks.get(a.id).favorite, marks.get(c.id).favorite], [true, false]);

      const query = BulkEdit.query(BookmarkQuery(tags: ['x'], limit: 1), BulkChange(trash: true));
      expect(marks.bulk(query).toSet(), {a.id, b.id}, reason: 'the limit does not count');
      expect(marks.get(a.id).isDeleted, isTrue);
      expect(marks.bulk(const BulkEdit.query(BookmarkQuery(), BulkChange(toRead: true))), [c.id]);

      expect(
        () => marks.bulk(BulkEdit.ids([c.id, const BookmarkId(999)], const BulkChange(addTags: ['z']))),
        throwsA(isA<BookmarkNotFound>()),
      );
      expect(marks.get(c.id).tags, ['y'], reason: 'nothing changed');
    });

    test('tags() says which tags go with each, most shared first, three at most', () {
      add('https://a.example/', tags: ['x', 'a', 'b', 'c', 'd']);
      add('https://b.example/', tags: ['x', 'd', 'c']);
      add('https://c.example/', tags: ['x', 'd']);
      final x = marks.tags().firstWhere((t) => t.name == 'x');
      expect(x.oftenWith, ['d', 'c', 'a']);
      expect(x.count, 3);
    });

    test('rename, and rename onto an existing tag merges', () {
      final a = add('https://a.example/', tags: ['dev', 'dart']);
      final b = add('https://b.example/', tags: ['development']);
      expect(marks.renameTag('Dev', 'Development'), isTrue);
      expect(marks.get(a.id).tags, ['dart', 'development']);
      expect(marks.get(b.id).tags, ['development']);
      expect([for (final t in marks.tags()) (t.name, t.count)], [('dart', 1), ('development', 2)]);
      expect(marks.renameTag('dart', 'Dart Lang'), isFalse);
      expect(marks.renameTag('dart lang', 'Dart Lang'), isFalse);
      expect(marks.get(a.id).tags, ['dart lang', 'development']);
      expect(marks.get(a.id).updatedAt, a.updatedAt);
      expect(() => marks.renameTag('nope', 'x'), throwsA(isA<TagNotFound>()));
      expect(() => marks.renameTag('development', ''), throwsA(isA<InvalidTag>()));
    });

    test('delete removes a tag from every bookmark', () {
      final a = add('https://a.example/', tags: ['x', 'y']);
      marks.deleteTag('X');
      expect(marks.get(a.id).tags, ['y']);
      expect(() => marks.deleteTag('x'), throwsA(isA<TagNotFound>()));
    });
  });

  group('query', () {
    List<String> urls(BookmarkQuery q) => [for (final b in marks.query(q).items) b.url];

    test('text: every word must match title, URL, description or a tag', () {
      add('https://dart.dev/', title: 'Dart language');
      marks.add(const NewBookmark(url: 'https://a.example/', description: 'All about DART and Flutter'));
      add('https://b.example/', tags: ['dart', 'web']);
      add('https://c.example/', title: 'Web things');
      expect(urls(const BookmarkQuery(text: 'dart')), hasLength(3));
      expect(urls(const BookmarkQuery(text: 'dart  WEB')), ['https://b.example/']);
      expect(urls(const BookmarkQuery(text: 'flutter dart')), ['https://a.example/']);
      expect(urls(const BookmarkQuery(text: 'nothing')), isEmpty);
    });

    test('text: % and _ are literal; non-ASCII tag words fold case', () {
      add('https://a.example/', title: '100% sure');
      add('https://b.example/', title: '100 sure');
      add('https://c.example/', title: 'snake_case');
      add('https://d.example/', title: 'snakeXcase');
      add('https://e.example/', tags: ['éte']);
      expect(urls(const BookmarkQuery(text: '0%')), ['https://a.example/']);
      expect(urls(const BookmarkQuery(text: 'e_c')), ['https://c.example/']);
      expect(urls(const BookmarkQuery(text: 'ÉTE')), ['https://e.example/']);
    });

    test('tags: any or all, without duplicate rows', () {
      add('https://a.example/', tags: ['x', 'y']);
      add('https://b.example/', tags: ['x']);
      add('https://c.example/', tags: ['z']);
      final any = marks.query(const BookmarkQuery(tags: ['X', 'y', 'x']));
      expect(any.items.map((b) => b.url), ['https://b.example/', 'https://a.example/']);
      expect(any.total, 2);
      expect(urls(const BookmarkQuery(tags: ['x', 'y'], tagMatch: TagMatch.all)), ['https://a.example/']);
      expect(urls(const BookmarkQuery(tags: ['nope'])), isEmpty);
    });

    test('state, invalid, to-read and favorite filters', () {
      final a = add('https://a.example/', toRead: true);
      final b = add('https://b.example/');
      marks.update(b.id, const BookmarkPatch(favorite: true));
      final c = add('https://c.example/');
      marks.delete(c.id);
      db.execute('UPDATE bookmarks SET invalid_at = 1 WHERE id = ?', [a.id.value]);

      expect(urls(const BookmarkQuery()), ['https://b.example/', 'https://a.example/']);
      expect(urls(const BookmarkQuery(state: BookmarkState.deleted)), ['https://c.example/']);
      expect(urls(const BookmarkQuery(state: BookmarkState.all)), hasLength(3));
      expect(urls(const BookmarkQuery(invalid: true)), ['https://a.example/']);
      expect(urls(const BookmarkQuery(invalid: false)), ['https://b.example/']);
      expect(urls(const BookmarkQuery(toRead: true)), ['https://a.example/']);
      expect(urls(const BookmarkQuery(favorite: true)), ['https://b.example/']);
      expect(urls(const BookmarkQuery(favorite: false, toRead: false)), isEmpty);
    });

    test('url: the one bookmark with that URL, in any form, in the trash too', () {
      add('https://a.example/page?x=1');
      final b = add('https://b.example/');
      marks.delete(b.id);
      expect(urls(const BookmarkQuery(url: 'HTTPS://A.example/page?x=1&utm_source=feed')), [
        'https://a.example/page?x=1',
      ]);
      expect(urls(const BookmarkQuery(url: 'https://a.example/page')), isEmpty);
      expect(urls(const BookmarkQuery(url: 'https://b.example')), isEmpty);
      expect(urls(const BookmarkQuery(url: 'https://b.example', state: BookmarkState.all)), ['https://b.example/']);
      expect(() => marks.query(const BookmarkQuery(url: 'about:blank')), throwsA(isA<UnsupportedScheme>()));
      expect(() => marks.query(const BookmarkQuery(url: 'not a url')), throwsA(isA<InvalidUrl>()));
    });

    test('sorts: created, updated, title', () {
      final a = marks.add(NewBookmark(url: 'https://a.example/', title: 'beta', createdAt: DateTime.utc(2021)));
      marks
        ..add(NewBookmark(url: 'https://b.example/', title: 'Alpha', createdAt: DateTime.utc(2022)))
        ..add(NewBookmark(url: 'https://c.example/', createdAt: DateTime.utc(2020)))
        ..update(a.id, const BookmarkPatch(title: 'Beta'));
      expect(urls(const BookmarkQuery()), ['https://b.example/', 'https://a.example/', 'https://c.example/']);
      expect(urls(const BookmarkQuery(sort: BookmarkSort.updated)).first, 'https://a.example/');
      expect(urls(const BookmarkQuery(sort: BookmarkSort.title)), [
        'https://b.example/',
        'https://a.example/',
        'https://c.example/',
      ]);
    });

    test('sorts by relevance: title, then tag, then URL or description; ties newest first', () {
      NewBookmark mark(
        String url,
        int year, {
        String title = '',
        String description = '',
        List<String> tags = const [],
      }) => NewBookmark(url: url, title: title, description: description, tags: tags, createdAt: DateTime.utc(year));
      marks
        ..add(mark('https://t.example/', 2020, title: 'Dart news'))
        ..add(mark('https://g.example/', 2021, tags: ['dart']))
        ..add(mark('https://dart.example/', 2022))
        ..add(mark('https://d.example/', 2023, description: 'about DART'))
        ..add(mark('https://vm.example/', 2024, title: 'The Dart VM', tags: ['dart']));
      const relevance = BookmarkQuery(text: 'dart', sort: BookmarkSort.relevance);
      expect(urls(relevance), [
        'https://vm.example/', // title + tag
        'https://t.example/', // title
        'https://g.example/', // tag
        'https://d.example/', // description, newer
        'https://dart.example/', // URL
      ]);
      expect(urls(const BookmarkQuery(text: 'dart vm', sort: BookmarkSort.relevance)).first, 'https://vm.example/');
      expect(urls(const BookmarkQuery(sort: BookmarkSort.relevance)), urls(const BookmarkQuery()));
      final page = marks.query(const BookmarkQuery(text: 'dart', sort: BookmarkSort.relevance, limit: 2, offset: 2));
      expect(page.total, 5);
      expect([for (final b in page.items) b.url], ['https://g.example/', 'https://d.example/']);
    });

    test('paging: limit and offset with the total of all matches', () {
      for (var i = 0; i < 7; i++) {
        add('https://example.com/$i', tags: ['t$i']);
      }
      final page = marks.query(const BookmarkQuery(limit: 3, offset: 3));
      expect(page.total, 7);
      expect(page.items.map((b) => b.url), ['https://example.com/3', 'https://example.com/2', 'https://example.com/1']);
      expect(page.items.map((b) => b.tags.single), ['t3', 't2', 't1']);
      final past = marks.query(const BookmarkQuery(offset: 10));
      expect(past.items, isEmpty);
      expect(past.total, 7);
    });

    test('limit and offset out of range are InvalidQuery', () {
      for (final q in const [BookmarkQuery(limit: 0), BookmarkQuery(limit: 501), BookmarkQuery(offset: -1)]) {
        expect(() => marks.query(q), throwsA(isA<InvalidQuery>()));
      }
      expect(marks.query(const BookmarkQuery(limit: BookmarkQuery.maxLimit)).items, isEmpty);
    });
  });

  test('stats count each view; only trash counts deleted bookmarks', () {
    expect(marks.stats().toJson(), {'active': 0, 'toRead': 0, 'favorites': 0, 'invalid': 0, 'trash': 0, 'untagged': 0});
    add('https://a.example/', toRead: true);
    final b = add('https://b.example/', toRead: true);
    marks
      ..update(b.id, const BookmarkPatch(favorite: true))
      ..delete(b.id);
    final c = add('https://c.example/');
    db.execute('UPDATE bookmarks SET invalid_at = 1 WHERE id IN (?, ?)', [b.id.value, c.id.value]);
    expect(marks.stats().toJson(), {'active': 2, 'toRead': 1, 'favorites': 0, 'invalid': 1, 'trash': 1, 'untagged': 2});
  });

  group('transaction', () {
    test('rolls everything back when the body throws', () {
      expect(
        () => marks.transaction(() {
          add('https://a.example/');
          add('https://a.example/');
        }),
        throwsA(isA<BookmarkExists>()),
      );
      expect(marks.query(const BookmarkQuery()).total, 0);
    });

    test('a failed inner step can be caught without losing the outer work', () {
      marks.transaction(() {
        add('https://a.example/', tags: ['t']);
        expect(() => add('https://a.example/'), throwsA(isA<BookmarkExists>()));
        add('https://b.example/');
      });
      expect(marks.query(const BookmarkQuery()).total, 2);
      expect(db.autocommit, isTrue);
    });

    test('when SQLite already rolled back, the original error surfaces', () {
      Never abort() {
        db.execute('ROLLBACK'); // What SQLite does by itself on disk full or interrupt.
        throw StateError('original');
      }

      expect(() => marks.transaction(abort), throwsA(isA<StateError>()));
      expect(() => marks.transaction(() => marks.transaction(abort)), throwsA(isA<StateError>()));
      expect(db.autocommit, isTrue);
      expect(add('https://a.example/').url, 'https://a.example/');
    });
  });
}
