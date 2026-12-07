@TestOn('browser')
library;

import 'package:dmarks_ui/dmarks_ui.dart';
import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart' show Disposer;
import 'package:test/test.dart';
import 'package:web/web.dart';

import 'support/fake_server.dart';

late HTMLElement root;
late FakeServer server;
late AppState state;
late Disposer scope;

Future<void> setUpState(List<Bookmark> marks, {Route route = const Route()}) async {
  server = FakeServer(marks);
  state = AppState(Api(server.send), debounce: Duration.zero);
  scope.add(state.dispose);
  state.start(route);
  await pumpQueue();
}

List<String> titles() => [for (final a in $$<HTMLElement>('.row .title', within: root)) a.textContent!];

void click(Element e) => (e as HTMLElement).click();

void press(EventTarget target, String key) =>
    target.dispatchEvent(KeyboardEvent('keydown', KeyboardEventInit(key: key, bubbles: true, cancelable: true)));

void main() {
  setUp(() {
    root = el('div');
    document.body!.appendChild(root);
    scope = Disposer();
  });
  tearDown(() {
    scope.dispose();
    root.remove();
  });

  group('list', () {
    final edited = <Bookmark>[];
    Future<void> mount(List<Bookmark> marks, {Route route = const Route()}) async {
      edited.clear();
      await setUpState(marks, route: route);
      scope.add(mountList(root, state, onEdit: edited.add));
    }

    test('renders rows with page text as text, never markup', () async {
      await mount([
        mark(1, title: '<b>bold</b>', description: '<img src=x onerror=alert(1)>', tags: ['dev']),
        mark(2, url: 'https://xn--bcher-kva.example/'),
      ]);
      expect(titles(), ['bücher.example', '<b>bold</b>']);
      expect(root.querySelector('b'), isNull);
      expect(root.querySelector('img'), isNull);
      expect($<HTMLElement>('.count', within: root).textContent, '2 bookmarks');
      final link = $<HTMLAnchorElement>('.title', within: root);
      expect(link.target, '_blank');
      expect(link.rel, 'noopener noreferrer');
    });

    test('shows the dead-link reason and the redirect suggestion', () async {
      await mount([mark(1, invalid: true, checkStatus: 410, redirectUrl: 'https://new.example/')]);
      expect($<HTMLElement>('.check', within: root).textContent, 'Dead link · HTTP 410');
      expect($<HTMLElement>('.redirect', within: root).textContent, 'Moved permanently to new.example');
    });

    test('the first row is selected; clicking a row selects it', () async {
      await mount([mark(1), mark(2)]);
      final rows = $$<HTMLElement>('.row', within: root);
      expect(rows.first.classList.contains('selected'), isTrue);
      click(rows.last.querySelector('.meta')!);
      expect(state.selected.value, 1);
      expect(rows.last.getAttribute('aria-current'), 'true');
      expect(rows.first.classList.contains('selected'), isFalse);
    });

    test('row buttons toggle, edit and delete', () async {
      await mount([mark(1), mark(2)]);
      click($('.row[data-id="1"] button.favorite', within: root));
      await pumpQueue();
      expect(server[1].favorite, isTrue);
      expect($('.row[data-id="1"] button.favorite', within: root).getAttribute('aria-pressed'), 'true');

      click($('.row[data-id="2"] button.edit', within: root));
      expect(edited.single.id.value, 2);

      click($('.row[data-id="2"] button.delete', within: root));
      await pumpQueue();
      expect(titles(), ['example.com/1']);
      expect(server[2].isDeleted, isTrue);
    });

    test('a tag filters the list, and its chip removes the filter', () async {
      await mount([
        mark(1, tags: ['dev']),
        mark(2),
      ]);
      click($('button.tag[data-tag="dev"]', within: root));
      await pumpQueue();
      expect(state.route.value.tag, 'dev');
      expect(titles(), ['example.com/1']);
      click($('.filter button', within: root));
      await pumpQueue();
      expect(titles(), hasLength(2));
    });

    test('load more appears while there is more', () async {
      server = FakeServer([for (var i = 1; i <= 3; i++) mark(i)]);
      state = AppState(Api(server.send), pageSize: 2);
      scope
        ..add(state.dispose)
        ..add(mountList(root, state, onEdit: (_) {}));
      state.start(const Route());
      await pumpQueue();
      final more = $<HTMLButtonElement>('.more', within: root);
      expect(more.hasAttribute('hidden'), isFalse);
      click(more);
      await pumpQueue();
      expect(titles(), hasLength(3));
      expect(more.hasAttribute('hidden'), isTrue);
    });

    test('an empty view says so', () async {
      await mount([], route: const Route(view: View.trash));
      expect($<HTMLElement>('.empty', within: root).textContent, 'The trash is empty.');
      await mount([mark(1)], route: const Route(text: 'zzz'));
      expect($<HTMLElement>('.empty', within: root).textContent, 'Nothing matches.');
    });

    test('trash rows offer restore', () async {
      await mount([mark(1, deleted: true)], route: const Route(view: View.trash));
      expect($$<HTMLElement>('.row button', within: root).map((b) => b.getAttribute('data-action')), ['restore']);
      click($('button.restore', within: root));
      await pumpQueue();
      expect(server[1].isDeleted, isFalse);
      expect(titles(), isEmpty);
    });
  });

  group('keys', () {
    late HTMLInputElement search;
    final opened = <int>[];
    final edited = <int>[];
    var modal = false;

    Future<void> mount(List<Bookmark> marks) async {
      opened.clear();
      edited.clear();
      modal = false;
      search = el('input', attrs: {'type': 'search'});
      root.appendChild(search);
      await setUpState(marks);
      scope.add(
        bindKeys(
          state,
          search: search,
          open: (b) => opened.add(b.id.value),
          edit: (b) => edited.add(b.id.value),
          modal: () => modal,
          target: root,
        ),
      );
    }

    test('move, open and edit the selection', () async {
      await mount([mark(1), mark(2), mark(3)]);
      press(root, 'j');
      press(root, 'ArrowDown');
      press(root, 'k');
      expect(state.selected.value, 1);
      press(root, 'Enter');
      press(root, 'e');
      expect(opened, [2]);
      expect(edited, [2]);
    });

    test('/ focuses the search; arrows and Enter work from it', () async {
      await mount([mark(1), mark(2)]);
      press(root, '/');
      expect(document.activeElement, search);
      press(search, 'ArrowDown');
      press(search, 'Enter');
      expect(opened, [1]);
      press(search, 'j');
      expect(state.selected.value, 1, reason: 'letters type in the field');
    });

    test('typing searches; Escape clears it', () async {
      await mount([mark(1, title: 'dart'), mark(2, title: 'css')]);
      search
        ..value = 'css'
        ..dispatchEvent(Event('input'));
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await pumpQueue();
      expect(state.items.value.single.id.value, 2);
      press(search, 'Escape');
      await pumpQueue();
      expect(search.value, '');
      expect(state.items.value, hasLength(2));
    });

    test('f, t and d act on the selection; nothing fires under a dialog', () async {
      await mount([mark(1), mark(2)]);
      press(root, 'f');
      press(root, 't');
      await pumpQueue();
      expect((server[2].favorite, server[2].toRead), (true, true));
      modal = true;
      press(root, 'd');
      await pumpQueue();
      expect(server[2].isDeleted, isFalse);
      modal = false;
      press(root, 'd');
      await pumpQueue();
      expect(server[2].isDeleted, isTrue);
    });
  });

  group('editor', () {
    late Editor editor;
    Future<void> mount(List<Bookmark> marks) async {
      await setUpState(marks);
      editor = Editor(root, state);
      scope.add(editor.dispose);
    }

    HTMLInputElement input(String name) => $<HTMLInputElement>('[name="$name"]', within: root);
    HTMLInputElement tagInput() => $<HTMLInputElement>('.tag-editor input', within: root);
    void submit() => $<HTMLFormElement>('dialog.editor form', within: root).requestSubmit();

    test('saves only what changed', () async {
      await mount([
        mark(1, title: 'Old', tags: ['a']),
      ]);
      editor.open(server[1]);
      expect(editor.isOpen, isTrue);
      expect(input('title').value, 'Old');
      input('title').value = 'New';
      server.log.clear();
      submit();
      await pumpQueue();
      expect(server.log, ['PATCH /api/bookmarks/1', 'GET /api/stats', 'GET /api/tags']);
      expect(server[1].title, 'New');
      expect(editor.isOpen, isFalse);
      expect(state.items.value.single.title, 'New');
    });

    test('adds tags with Enter and commas, removes them with their button', () async {
      await mount([
        mark(1, tags: ['a']),
      ]);
      editor.open(server[1]);
      tagInput().value = 'Two Words';
      press(tagInput(), 'Enter');
      tagInput()
        ..value = 'x, y'
        ..dispatchEvent(Event('input'));
      expect(tagInput().value, ' y');
      click($('.chips button[data-tag="a"]', within: root));
      expect($$<HTMLElement>('.chips .chip', within: root).map((c) => c.textContent), ['two words', 'x']);
      submit();
      await pumpQueue();
      expect(server[1].tags, ['two words', 'x', 'y']);
    });

    test('a URL conflict keeps the dialog open and says why', () async {
      await mount([mark(1), mark(2)]);
      editor.open(server[1]);
      input('url').value = 'https://example.com/2';
      submit();
      await pumpQueue();
      expect(editor.isOpen, isTrue);
      final error = $<HTMLElement>('.form-error', within: root);
      expect(error.hasAttribute('hidden'), isFalse);
      expect(error.textContent, contains('Bookmark 2 already has'));
    });
  });

  group('tags view', () {
    late Prompt prompt;
    Future<void> mount(List<Bookmark> marks) async {
      await setUpState(marks, route: const Route(view: View.tags));
      final view = el<HTMLElement>('section');
      root.appendChild(view);
      prompt = Prompt(root);
      scope
        ..add(prompt.dispose)
        ..add(mountTags(view, state, prompt));
    }

    List<String> names() => [for (final b in $$<HTMLElement>('.tag-list button.tag', within: root)) b.textContent!];

    test('lists tags by use, narrowed by the search text', () async {
      await mount([
        mark(1, tags: ['a', 'b']),
        mark(2, tags: ['b']),
      ]);
      expect(names(), ['b', 'a']);
      state.type('a');
      expect(names(), ['a']);
    });

    test('rename asks for the new name', () async {
      await mount([
        mark(1, tags: ['old']),
      ]);
      click($('.tag-list button.rename', within: root));
      expect(prompt.isOpen, isTrue);
      final field = $<HTMLInputElement>('dialog.prompt input', within: root)..value = 'fresh';
      field.form!.requestSubmit();
      await pumpQueue();
      expect(names(), ['fresh']);
      expect(server[1].tags, ['fresh']);
    });

    test('delete asks first; cancel keeps the tag', () async {
      await mount([
        mark(1, tags: ['x']),
      ]);
      click($('.tag-list button.delete', within: root));
      click($$<HTMLButtonElement>('dialog.prompt button', within: root).first);
      await pumpQueue();
      expect(names(), ['x']);
      click($('.tag-list button.delete', within: root));
      $<HTMLFormElement>('dialog.prompt form', within: root).requestSubmit();
      await pumpQueue();
      expect(names(), isEmpty);
    });
  });

  group('shell', () {
    test('nav shows counts and switches views', () async {
      await setUpState([mark(1, favorite: true), mark(2)]);
      scope.add(mountNav(root, state));
      await pumpQueue();
      final favorites = $<HTMLAnchorElement>('a[data-view="favorites"]', within: root);
      expect(favorites.querySelector('.n')!.textContent, '1');
      expect(favorites.getAttribute('href'), '?view=favorites');
      expect($('a[data-view=""]', within: root).getAttribute('aria-current'), 'page');
      click(favorites);
      expect(state.route.value.view, View.favorites);
      expect(favorites.getAttribute('aria-current'), 'page');
    });

    test('the toast shows a notice and runs its action', () async {
      await setUpState([mark(1, title: 'One')]);
      scope.add(mountToast(root, state));
      expect(root.hasAttribute('hidden'), isTrue);
      await state.delete(state.items.value.single);
      expect(root.hasAttribute('hidden'), isFalse);
      expect($<HTMLElement>('.message', within: root).textContent, 'Moved “One” to the trash');
      click($('.action', within: root));
      await pumpQueue();
      expect(server[1].isDeleted, isFalse);
      expect(root.hasAttribute('hidden'), isTrue);
    });
  });
}
