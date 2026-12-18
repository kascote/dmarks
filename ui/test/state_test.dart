import 'package:dmarks_ui/src/api.dart';
import 'package:dmarks_ui/src/edit.dart';
import 'package:dmarks_ui/src/route.dart';
import 'package:dmarks_ui/src/state.dart';
import 'package:model/model.dart';
import 'package:test/test.dart';

import 'support/fake_server.dart';

void main() {
  late FakeServer server;
  late AppState state;

  AppState make(List<Bookmark> marks, {int pageSize = 50}) {
    server = FakeServer(marks);
    return state = AppState(Api(server.send), pageSize: pageSize);
  }

  List<int> ids() => [for (final b in state.items.value) b.id.value];

  tearDown(() => state.dispose());

  test('start loads the route, the counts and the tags', () async {
    make([
      mark(1, tags: ['a']),
      mark(2, favorite: true),
      mark(3, deleted: true),
    ]).start(const Route());
    await pumpQueue();
    expect(ids(), [2, 1]);
    expect(state.total.value, 2);
    expect(state.selected.value, 0);
    expect(state.stats.value!.trash, 1);
    expect(state.tags.value.single.name, 'a');
  });

  test('views narrow the list', () async {
    make([mark(1, toRead: true), mark(2, favorite: true), mark(3, deleted: true), mark(4, invalid: true)]);
    for (final (view, expected) in [
      (View.toRead, [1]),
      (View.favorites, [2]),
      (View.trash, [3]),
      (View.invalid, [4]),
    ]) {
      state.go(Route(view: view));
      await pumpQueue();
      expect(ids(), expected, reason: view.name);
    }
  });

  test('typing waits for a pause before searching', () async {
    make([mark(1, title: 'dart'), mark(2, title: 'css')]).start(const Route());
    await pumpQueue();
    server.log.clear();
    state
      ..type('d')
      ..type('da')
      ..type('dar');
    expect(state.route.value.text, 'dar');
    await pumpQueue();
    expect(server.log, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await pumpQueue();
    expect(
      server.log,
      unorderedEquals(['GET /api/bookmarks?q=dar&sort=relevance', 'GET /api/bookmarks/tags?q=dar&sort=relevance']),
    );
    expect(ids(), [1]);
  });

  test('a newer search cancels the one in flight', () async {
    make([mark(1, title: 'dart'), mark(2, title: 'css')])
      ..start(const Route())
      ..go(const Route(text: 'css'));
    server.hold = true;
    await pumpQueue();
    // The first list request was not held; hold the next two.
    state
      ..go(const Route(text: 'dart'))
      ..go(const Route(text: 'css'));
    await pumpQueue();
    expect(server.held, hasLength(1), reason: 'the dart request was cancelled');
    await server.release();
    expect(ids(), [2]);
    expect(state.loading.value, isFalse);
  });

  test('only the first page loads; more says whether more match', () async {
    make([for (var i = 1; i <= 5; i++) mark(i)], pageSize: 2).start(const Route());
    await pumpQueue();
    expect(ids(), [5, 4]);
    expect((state.total.value, state.hasMore.value), (5, true));
    state.go(const Route(text: 'example.com/5'));
    await pumpQueue();
    expect(ids(), [5]);
    expect(state.hasMore.value, isFalse);
  });

  test('a reload keeps the selected bookmark; a new route starts at the top', () async {
    make([mark(1), mark(2), mark(3)]).start(const Route());
    await pumpQueue();
    state.move(1);
    expect(state.current.value!.id.value, 2);
    server.hold = true;
    final reload = state.reload();
    await pumpQueue();
    state.move(1); // while the reload is in flight
    server.hold = false;
    await server.release();
    await reload;
    expect(state.current.value!.id.value, 1, reason: 'the key pressed meanwhile is kept');

    await state.api.add(const NewBookmark(url: 'https://example.com/4'));
    await state.reload();
    expect(state.current.value!.id.value, 1, reason: 'it follows the bookmark, not the place');

    state.go(const Route(view: View.favorites));
    await pumpQueue();
    state.go(const Route());
    await pumpQueue();
    expect(state.selected.value, 0);
  });

  test('move keeps the selection inside the list', () async {
    make([mark(1), mark(2), mark(3)]).start(const Route());
    await pumpQueue();
    state.move(-1);
    expect(state.selected.value, 0);
    state
      ..move(1)
      ..move(5);
    expect(state.current.value!.id.value, 1);
  });

  test('toggles replace the bookmark in place', () async {
    make([mark(1), mark(2)]).start(const Route());
    await pumpQueue();
    await state.toggleFavorite(state.items.value[1]);
    await state.toggleToRead(state.items.value[1]);
    expect(state.items.value[1].favorite, isTrue);
    expect(state.items.value[1].toRead, isTrue);
    await pumpQueue();
    expect(state.stats.value!.favorites, 1);
  });

  test('delete removes the row, and Undo puts it back in place', () async {
    make([mark(1, title: 'One'), mark(2), mark(3)]).start(const Route());
    await pumpQueue();
    await state.delete(state.items.value[1]);
    expect(ids(), [3, 1]);
    expect(state.total.value, 2);
    final notice = state.notice.value!;
    expect(notice.text, 'Moved “example.com/2” to the trash');
    notice.action!.run();
    await pumpQueue();
    expect(ids(), [3, 2, 1]);
    expect(state.total.value, 3);
    expect(server[2].isDeleted, isFalse);
    expect(state.notice.value, isNull);
  });

  test('restore takes a bookmark out of the trash view', () async {
    make([mark(1, deleted: true), mark(2, deleted: true)]).start(const Route(view: View.trash));
    await pumpQueue();
    await state.restore(state.items.value.first);
    expect(ids(), [1]);
    expect(state.notice.value!.text, startsWith('Restored'));
  });

  test('a failed change says why', () async {
    make([mark(1)]).start(const Route());
    await pumpQueue();
    server.failNext = 500;
    await state.toggleFavorite(state.items.value.single);
    expect(state.notice.value!.error, isTrue);
    expect(state.notice.value!.text, 'Failed on purpose');
    expect(state.items.value.single.favorite, isFalse);
  });

  test('a failed load is shown, and the next one clears it', () async {
    make([mark(1)]);
    server.failNext = 500;
    state.start(const Route());
    await pumpQueue();
    expect(state.loadError.value, 'Failed on purpose');
    await state.reload();
    expect(state.loadError.value, isNull);
    expect(ids(), [1]);
  });

  test('merge and delete several tags; the picked tag follows', () async {
    make([
      mark(1, tags: ['a', 'b']),
      mark(2, tags: ['c']),
      mark(3, tags: ['d']),
    ]).start(const Route(tags: ['b']));
    await pumpQueue();
    expect(await state.mergeTags(['a', 'b', 'c'], 'Z'), isTrue);
    await pumpQueue();
    expect(state.route.value.tags, ['z']);
    expect([for (final t in state.tags.value) t.name], ['d', 'z']);
    expect(ids(), [2, 1]);
    expect(await state.deleteTags(['z', 'd']), isTrue);
    await pumpQueue();
    expect(state.route.value.tags, isEmpty);
    expect(state.tags.value, isEmpty);
    expect(await state.deleteTags(['gone']), isFalse);
    expect(state.notice.value!.error, isTrue);
  });

  test('save replaces the bookmark; a conflict is thrown for the form', () async {
    make([mark(1), mark(2)]).start(const Route());
    await pumpQueue();
    final b = server[1];
    await state.save(b, Edit.between(b, url: b.url, title: 'T', description: '', tags: ['x']));
    expect(state.items.value[1].title, 'T');
    final conflict = Edit.between(b, url: 'https://example.com/2', title: 'T', description: '', tags: ['x']);
    await expectLater(state.save(b, conflict), throwsA(isA<ApiException>()));
  });

  test('each tag picked narrows the list in its view; drop widens it again', () async {
    make([
      mark(1, tags: ['a', 'b'], toRead: true),
      mark(2, tags: ['a'], toRead: true),
      mark(3, tags: ['a', 'b']),
    ]).start(const Route(view: View.toRead));
    await pumpQueue();
    expect([for (final t in state.shownTags.value) (t.name, t.count)], [('a', 2), ('b', 1)]);
    state.pickTag('a');
    await pumpQueue();
    expect(ids(), [2, 1]);
    state.pickTag('b');
    await pumpQueue();
    expect(state.route.value.tags, ['a', 'b']);
    expect(state.route.value.view, View.toRead);
    expect(ids(), [1]);
    expect([for (final t in state.shownTags.value) (t.name, t.count)], [('a', 1), ('b', 1)]);
    state.pickTag('b');
    expect(state.route.value.tags, ['a', 'b'], reason: 'a tag is picked once');
    state.dropTag('a');
    await pumpQueue();
    expect(state.route.value.tags, ['b']);
    expect(ids(), [1]);

    state
      ..go(const Route(view: View.tags, tags: ['b']))
      ..pickTag('a');
    expect(state.route.value.view, View.all, reason: 'off a list, a tag starts one');
    expect(state.route.value.tags, ['a']);
    await pumpQueue();
    state.go(const Route(view: View.tags));
    await pumpQueue();
    expect(state.shownTags.value, isEmpty);
  });

  test('renaming the filtered tag follows it', () async {
    make([
      mark(1, tags: ['old']),
    ]).start(const Route(tags: ['x', 'old']));
    await pumpQueue();
    await state.renameTag('old', ' New ');
    await pumpQueue();
    expect(state.route.value.tags, ['x', 'new'], reason: 'in the same place');
    expect(state.tags.value.single.name, 'new');
    await state.deleteTag('new');
    await pumpQueue();
    expect(state.route.value.tags, ['x']);
  });

  group('checks', () {
    BookmarkId id(int n) => BookmarkId(n);
    List<int> checked() => [for (final i in state.checks.ids.value) i.value]..sort();

    test('one by one, a range from the last one, every match; a new route clears them', () async {
      make([for (var i = 1; i <= 6; i++) mark(i)], pageSize: 5).start(const Route());
      await pumpQueue();
      expect(ids(), [6, 5, 4, 3, 2]);
      final checks = state.checks
        ..toggle(id(5))
        ..extendTo(id(3));
      expect(checked(), [3, 4, 5]);
      checks.toggle(id(4));
      expect((checks.count.value, checks.any.value), (2, true));
      checks.extendTo(id(2));
      expect(checked(), [2, 3, 4, 5], reason: 'from the last one toggled');

      checks.checkEvery();
      expect((checks.every.value, checks.count.value), (true, 6));
      checks.toggle(id(6));
      expect(checks.every.value, isFalse);
      expect(checked(), [2, 3, 4, 5], reason: 'the others listed stay');

      await state.reload();
      expect(checked(), [2, 3, 4, 5], reason: 'the same route keeps them');
      state.go(const Route(view: View.favorites));
      await pumpQueue();
      expect(checks.any.value, isFalse);
    });

    test('favorite and to read all, or undo them all when every one is', () async {
      make([mark(1, favorite: true), mark(2), mark(3)]).start(const Route());
      await pumpQueue();
      state.checks
        ..toggle(id(1))
        ..toggle(id(2));
      expect(await state.favoriteChecked(), isTrue);
      expect([server[1].favorite, server[2].favorite, server[3].favorite], [true, true, false]);
      expect(state.notice.value!.text, '2 bookmarks in favorites');
      expect(checked(), [1, 2], reason: 'they stay checked');
      await state.favoriteChecked();
      expect([server[1].favorite, server[2].favorite], [false, false]);
      expect(state.items.value.where((b) => b.favorite), isEmpty, reason: 'the list is loaded again');
      await state.toReadChecked();
      expect([server[1].toRead, server[2].toRead, server[3].toRead], [true, true, false]);
    });

    test('every match goes as the query, past the bookmarks listed', () async {
      make([
        for (var i = 1; i <= 4; i++) mark(i, tags: ['a']),
        mark(5),
      ], pageSize: 2).start(const Route(tags: ['a']));
      await pumpQueue();
      state.checks.checkEvery();
      server.log.clear();
      await state.retagChecked(add: ['b'], remove: ['a']);
      expect(server.log.first, 'POST /api/bookmarks/bulk');
      expect(
        [for (var i = 1; i <= 5; i++) server[i].tags],
        [
          ['b'],
          ['b'],
          ['b'],
          ['b'],
          <String>[],
        ],
      );
      expect(state.notice.value!.text, 'Changed the tags of 4 bookmarks');
      expect(state.items.value, isEmpty, reason: 'none has a any more');
    });

    test('trash clears the checks, and Undo brings them all back', () async {
      make([mark(1), mark(2), mark(3)]).start(const Route());
      await pumpQueue();
      state.checks
        ..toggle(id(1))
        ..toggle(id(3));
      expect(await state.trashChecked(), isTrue);
      expect(ids(), [2]);
      expect(state.checks.any.value, isFalse);
      expect(state.notice.value!.text, 'Moved 2 bookmarks to the trash');
      state.notice.value!.action!.run();
      await pumpQueue();
      expect(ids(), [3, 2, 1]);
      expect(state.notice.value!.text, 'Restored 2 bookmarks');

      state
        ..go(const Route(view: View.trash))
        ..checks.toggle(id(9));
      server.failNext = 500;
      expect(await state.restoreChecked(), isFalse);
      expect(state.notice.value!.error, isTrue);
    });
  });

  test('the tags view loads no bookmarks', () async {
    make([mark(1)]).start(const Route(view: View.tags));
    await pumpQueue();
    expect(server.log, isNot(contains(startsWith('GET /api/bookmarks'))));
    expect(state.items.value, isEmpty);
    expect(state.loading.value, isFalse);
  });

  test('typing on the bookmarklet page goes to All', () async {
    make([mark(1, title: 'dart')]).start(const Route(view: View.bookmarklet));
    await pumpQueue();
    expect(server.log, isNot(contains(startsWith('GET /api/bookmarks'))));
    state.type('dart');
    expect(state.route.value.view, View.all);
  });
}
