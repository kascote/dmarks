import 'package:model/model.dart';
import 'package:test/test.dart';

void main() {
  group('BookmarkQuery params', () {
    test('defaults give no params, and no params give the defaults', () {
      expect(const BookmarkQuery().toParams(), isEmpty);
      final q = BookmarkQuery.fromParams(const {});
      expect(q.text, '');
      expect(q.state, BookmarkState.active);
      expect(q.limit, BookmarkQuery.defaultLimit);
      expect(q.invalid, isNull);
    });

    test('round-trip every field', () {
      const q = BookmarkQuery(
        text: 'dart web',
        url: 'https://example.com/a?b=1&c=2',
        tags: ['a', 'b c'],
        tagMatch: TagMatch.all,
        state: BookmarkState.deleted,
        invalid: false,
        toRead: true,
        favorite: false,
        sort: BookmarkSort.title,
        limit: 10,
        offset: 20,
      );
      final params = q.toParams();
      expect(params['tag'], ['a', 'b c']);
      final back = BookmarkQuery.fromParams(params);
      expect(back.toParams(), params);
      expect(back.tagMatch, TagMatch.all);
      expect(back.invalid, isFalse);
      expect(back.offset, 20);
      expect(back.url, 'https://example.com/a?b=1&c=2');
    });

    test('reads what a URL gives', () {
      final q = BookmarkQuery.fromParams(Uri.parse('/x?q=dart&tag=a&tag=b&toRead=true').queryParametersAll);
      expect(q.text, 'dart');
      expect(q.tags, ['a', 'b']);
      expect(q.toRead, isTrue);
    });

    for (final (params, why) in [
      (
        {
          'nope': ['1'],
        },
        'unknown',
      ),
      (
        {
          'q': ['a', 'b'],
        },
        'repeated',
      ),
      (
        {
          'state': ['gone'],
        },
        'bad enum',
      ),
      (
        {
          'toRead': ['yes'],
        },
        'bad bool',
      ),
      (
        {
          'limit': ['ten'],
        },
        'bad int',
      ),
    ]) {
      test('rejects $why', () {
        expect(() => BookmarkQuery.fromParams(params), throwsA(isA<InvalidQuery>()));
      });
    }
  });

  group('request bodies', () {
    test('NewBookmark round-trips, with defaults for what is missing', () {
      final draft = NewBookmark.fromJson({'url': 'https://a.example/'});
      expect(draft.title, '');
      expect(draft.tags, isEmpty);
      expect(draft.toRead, isFalse);
      const full = NewBookmark(url: 'u', title: 't', description: 'd', tags: ['x'], toRead: true, favorite: true);
      expect(NewBookmark.fromJson(full.toJson()).toJson(), full.toJson());
    });

    test('NewBookmark needs a url and rejects unknown or mistyped fields', () {
      expect(() => NewBookmark.fromJson({'title': 'x'}), throwsFormatException);
      expect(() => NewBookmark.fromJson({'url': 'u', 'id': 1}), throwsFormatException);
      expect(() => NewBookmark.fromJson({'url': 'u', 'tags': 'a,b'}), throwsFormatException);
      expect(
        () => NewBookmark.fromJson({
          'url': 'u',
          'tags': [1],
        }),
        throwsFormatException,
      );
      expect(() => NewBookmark.fromJson([]), throwsFormatException);
    });

    test('BookmarkPatch carries only the fields given', () {
      final patch = BookmarkPatch.fromJson({'title': 'New', 'favorite': true});
      expect(patch.title, 'New');
      expect(patch.url, isNull);
      expect(patch.toJson(), {'title': 'New', 'favorite': true});
      expect(BookmarkPatch.fromJson(<String, Object?>{}).toJson(), isEmpty);
    });

    test('BookmarkPatch rejects null values and unknown fields', () {
      expect(() => BookmarkPatch.fromJson({'title': null}), throwsFormatException);
      expect(() => BookmarkPatch.fromJson({'tags': <String>[]}), throwsFormatException);
    });
  });

  group('ApiError', () {
    test('is {"error": message}', () {
      final e = ApiError.of(const BookmarkNotFound(BookmarkId(3)));
      expect(e.toJson(), {'error': 'No bookmark 3'});
      expect(ApiError.fromJson(e.toJson()).existing, isNull);
    });

    test('a URL conflict names the bookmark that has it', () {
      final e = ApiError.of(const BookmarkExists(BookmarkId(4), 'https://a.example/', deleted: true));
      expect(e.toJson(), {
        'error': 'Bookmark 4 already has https://a.example/ (deleted)',
        'existing': {'id': 4, 'deleted': true},
      });
      final back = ApiError.fromJson(e.toJson());
      expect(back.existing?.id, const BookmarkId(4));
      expect(back.existing?.deleted, isTrue);
    });
  });

  test('Stats round-trips', () {
    const stats = Stats(active: 5, toRead: 1, favorites: 2, invalid: 3, trash: 4, untagged: 6);
    expect(Stats.fromJson(stats.toJson()).toJson(), stats.toJson());
    expect(() => Stats.fromJson({'active': 1}), throwsFormatException);
  });
}
