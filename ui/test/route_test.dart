import 'package:dmarks_ui/src/route.dart';
import 'package:model/model.dart';
import 'package:test/test.dart';

void main() {
  group('Route', () {
    test('reads the page URL, ignoring unknown parameters and views', () {
      final r = Route.parse('?q=dart%20lang&tag=dev&view=trash&x=1');
      expect(r.text, 'dart lang');
      expect(r.tag, 'dev');
      expect(r.view, View.trash);
      expect(Route.parse('?view=nope').view, View.all);
      expect(Route.parse('').toSearch(), '');
      expect(Route.parse('tag=%20').tag, isNull);
    });

    test('writes only what differs from the default, and reads it back', () {
      expect(const Route().toSearch(), '');
      const r = Route(text: 'a b&c', tag: 'c/d', view: View.favorites);
      final back = Route.parse(r.toSearch());
      expect((back.text, back.tag, back.view), (r.text, r.tag, r.view));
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

    test('copyWith can clear the tag', () {
      const r = Route(text: 'x', tag: 'dev');
      expect(r.copyWith(tag: () => null).tag, isNull);
      expect(r.copyWith(view: View.toRead).tag, 'dev');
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

    test('carries the text, the tag and the page', () {
      final q = const Route(text: 'dart vm', tag: 'dev').query(limit: 20, offset: 40);
      expect(q.toParams(), {
        'q': ['dart vm'],
        'tag': ['dev'],
        'sort': ['relevance'],
        'limit': ['20'],
        'offset': ['40'],
      });
    });
  });

  test('View counts come from the stats', () {
    const stats = Stats(active: 10, toRead: 2, favorites: 3, invalid: 1, trash: 4);
    expect([for (final v in View.values) v.count(stats)], [10, 2, 3, 1, 4, null, null]);
  });
}
