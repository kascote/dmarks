import 'package:dmarks_ui/src/route.dart';
import 'package:model/model.dart';
import 'package:test/test.dart';

void main() {
  group('Route', () {
    test('reads the page URL, ignoring unknown parameters and views', () {
      final r = Route.parse('?q=dart%20lang&tag=dev&view=trash&x=1');
      expect(r.text, 'dart lang');
      expect(r.tags, ['dev']);
      expect(r.view, View.trash);
      expect(Route.parse('?view=nope').view, View.all);
      expect(Route.parse('').toSearch(), '');
      expect(Route.parse('tag=%20').tags, isEmpty);
      expect(Route.parse('tag=a&tag=b&tag=a').tags, ['a', 'b']);
    });

    test('writes only what differs from the default, and reads it back', () {
      expect(const Route().toSearch(), '');
      const r = Route(text: 'a b&c', tags: ['c/d', 'e'], view: View.favorites);
      expect(r.toSearch(), '?q=a+b%26c&tag=c%2Fd&tag=e&view=favorites');
      final back = Route.parse(r.toSearch());
      expect((back.text, back.view), (r.text, r.view));
      expect(back.tags, r.tags);
      expect(back.sameTags(r), isTrue);
      expect(back.sameTags(const Route(tags: ['e', 'c/d'])), isFalse);
    });

    test('the bookmarklet page is a view that lists no bookmarks', () {
      expect(Route.parse('?view=bookmarklet').view, View.bookmarklet);
      expect(
        [
          for (final v in View.values)
            if (!v.listsBookmarks) v,
        ],
        [View.tags, View.bookmarklet],
      );
    });

    test('copyWith can clear the tags', () {
      const r = Route(text: 'x', tags: ['dev']);
      expect(r.copyWith(tags: []).tags, isEmpty);
      expect(r.copyWith(view: View.toRead).tags, ['dev']);
    });
  });

  group('Route.query', () {
    test('maps each view to a bookmark query', () {
      expect(const Route(view: View.toRead).query().toRead, isTrue);
      expect(const Route(view: View.favorites).query().favorite, isTrue);
      expect(const Route(view: View.invalid).query().invalid, isTrue);
      expect(const Route(view: View.invalid).query().state, BookmarkState.active);
      final trash = const Route(view: View.trash).query();
      expect((trash.state, trash.sort), (BookmarkState.deleted, BookmarkSort.updated));
      expect(const Route().query().toParams(), isEmpty);
      expect(const Route(text: ' ').query().sort, BookmarkSort.created);
      expect(const Route(text: 'x', view: View.trash).query().sort, BookmarkSort.updated);
    });

    test('carries the text, the tags (all of them must match) and the page', () {
      final q = const Route(text: 'dart vm', tags: ['dev', 'vm']).query(limit: 20, offset: 40);
      expect(q.toParams(), {
        'q': ['dart vm'],
        'tag': ['dev', 'vm'],
        'tagMatch': ['all'],
        'sort': ['relevance'],
        'limit': ['20'],
        'offset': ['40'],
      });
    });
  });

  test('View counts come from the stats', () {
    const stats = Stats(active: 10, toRead: 2, favorites: 3, invalid: 1, trash: 4, untagged: 0);
    expect([for (final v in View.values) v.count(stats)], [10, 2, 3, 1, 4, null, null]);
  });
}
