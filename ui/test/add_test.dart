import 'package:dmarks_ui/src/add.dart';
import 'package:dmarks_ui/src/api.dart';
import 'package:dmarks_ui/src/bookmarklet.dart';
import 'package:model/model.dart';
import 'package:test/test.dart';

import 'support/fake_server.dart';

void main() {
  group('AddRequest', () {
    test('reads what the bookmarklet sends', () {
      final r = AddRequest.parse('?url=https%3A%2F%2Fa.example%2F%3Fx%3D1&title=+A+page+&text=Some+text&later=1');
      expect((r.url, r.title, r.text, r.later), ('https://a.example/?x=1', 'A page', 'Some text', true));
      final form = r.form;
      expect((form.description, form.toRead), ('Some text', true));
      expect(form.tags, isEmpty);
    });

    test('every parameter is optional', () {
      final r = AddRequest.parse('');
      expect((r.url, r.title, r.text, r.later), ('', '', '', false));
      expect(AddRequest.parse('later=yes').later, isFalse);
    });
  });

  test('mergeForm adds without overriding', () {
    final existing = mark(1, title: 'Kept', tags: ['a'], favorite: true);
    const form = (
      url: 'https://other.example/',
      title: 'Page title',
      description: ' Selected ',
      tags: ['b', 'a'],
      toRead: true,
      favorite: false,
    );
    final merged = mergeForm(existing, form);
    expect(merged.url, existing.url);
    expect(merged.title, 'Kept');
    expect(merged.description, 'Selected');
    expect(merged.tags, ['a', 'b']);
    expect((merged.toRead, merged.favorite), (true, true));
  });

  group('AddState', () {
    late FakeServer server;
    late AddState state;

    AddState make(List<Bookmark> marks) {
      server = FakeServer(marks);
      return state = AddState(Api(server.send));
    }

    AddForm edited(AddForm form, {List<String>? tags, String? url}) => (
      url: url ?? form.url,
      title: form.title,
      description: form.description,
      tags: tags ?? form.tags,
      toRead: form.toRead,
      favorite: form.favorite,
    );

    test('a new URL keeps the request, and saving adds it', () async {
      final form = await make([]).start(const AddRequest(url: 'https://a.example', title: 'A', later: true));
      expect(state.phase.value, AddPhase.ready);
      expect(state.existing.value, isNull);
      expect(state.heading.value, 'Add bookmark');
      expect(form.title, 'A');

      expect(await state.save(edited(form, tags: ['dart'])), isNull);
      expect(state.phase.value, AddPhase.saved);
      expect(state.heading.value, 'Saved');
      final saved = server[1];
      expect((saved.url, saved.title, saved.toRead), ('https://a.example/', 'A', true));
      expect(saved.tags, ['dart']);
      expect(server.log, contains('POST /api/bookmarks'));
    });

    test('a saved URL shows that bookmark, merged, and saving edits it', () async {
      final form = await make([
        mark(1, url: 'https://a.example/', tags: ['x']),
      ]).start(const AddRequest(url: 'https://A.example/?utm_source=feed', title: 'A', later: true));
      expect(state.existing.value?.id.value, 1);
      expect(state.heading.value, 'Already saved');
      expect(state.note.value, startsWith('Saved on '));
      expect((form.url, form.title, form.toRead), ('https://a.example/', 'A', true));
      expect(form.tags, ['x']);

      await state.save(edited(form, tags: ['x', 'y']));
      expect(state.phase.value, AddPhase.saved);
      expect(server.log, isNot(contains('POST /api/bookmarks')));
      final b = server[1];
      expect((b.title, b.toRead), ('A', true));
      expect(b.tags, ['x', 'y']);
    });

    test('a bookmark in the trash is restored on save', () async {
      final form = await make([mark(1, url: 'https://a.example/', deleted: true)])
          .start(const AddRequest(url: 'https://a.example/'));
      expect(state.heading.value, 'In the trash');
      expect(state.note.value, contains('Saving restores it'));
      await state.save(form);
      expect(server[1].isDeleted, isFalse);
      expect(state.phase.value, AddPhase.saved);
    });

    test('a URL taken meanwhile switches to that bookmark with the changes merged', () async {
      final form = await make([]).start(const AddRequest(url: 'https://a.example/', title: 'A'));
      await Api(server.send).add(const NewBookmark(url: 'https://a.example/', tags: ['x']));
      final refill = await state.save(edited(form, tags: ['y']));
      expect(state.phase.value, AddPhase.ready);
      expect(state.existing.value?.id.value, 1);
      expect(state.error.value, contains('saved already'));
      expect(refill!.tags, ['x', 'y']);
      expect(refill.title, 'A');

      await state.save(refill);
      expect(state.phase.value, AddPhase.saved);
      expect(server[1].tags, ['x', 'y']);
    });

    test('a URL that cannot be saved is said at once; an empty one is not', () async {
      await make([]).start(const AddRequest(url: 'about:blank'));
      expect(state.phase.value, AddPhase.ready);
      expect(state.error.value, contains('about'));
      expect(server.log, isNot(contains(startsWith('GET /api/bookmarks'))));

      await make([]).start(const AddRequest());
      expect(state.error.value, isNull);
    });

    test('a failed save says why and can be retried', () async {
      final form = await make([]).start(const AddRequest(url: 'https://a.example/'));
      server.failNext = 500;
      expect(await state.save(form), isNull);
      expect((state.phase.value, state.error.value), (AddPhase.ready, 'Failed on purpose'));
      await state.save(form);
      expect(state.phase.value, AddPhase.saved);
    });

    test('start loads the tags for autocomplete', () async {
      await make([
        mark(1, tags: ['dart']),
      ]).start(const AddRequest(url: 'https://b.example/'));
      await pumpQueue();
      expect(state.tags.value.map((t) => t.name), ['dart']);
    });
  });

  group('bookmarklet', () {
    test('opens /add on the given server with the page, in a popup', () {
      final code = bookmarklet('http://localhost:8080');
      expect(code, startsWith('javascript:'));
      expect(code, contains("window.open('http://localhost:8080/add?'"));
      expect(code, contains('url:location.href,title:document.title,text:s'));
      expect(code, contains("'dmarks','popup,"));
      expect(code, isNot(contains('later')));
    });

    test('read later adds later=1', () {
      expect(bookmarklet('http://localhost:9000', later: true), contains("+'&later=1'"));
    });

    test('has nothing a javascript: URL would decode or cut', () {
      for (final code in [bookmarklet('http://localhost:8080'), bookmarklet('http://127.0.0.1:1', later: true)]) {
        expect(code, isNot(contains('%')));
        expect(code, isNot(contains('#')));
        expect(code, isNot(contains('"')));
      }
    });
  });
}
