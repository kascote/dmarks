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
      expect($<HTMLElement>('.count', within: root).textContent, '2 bookmarks, newest first');
      expect($<HTMLElement>('.list-head h1', within: root).textContent, 'All bookmarks');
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

    test('only the selected row and its links and buttons are Tab stops', () async {
      await mount([mark(1), mark(2), mark(3)]);
      List<String?> stops(int i) {
        final row = $$<HTMLElement>('.row', within: root)[i];
        return [
          for (final e in [row, ...$$<HTMLElement>('a, button', within: row)]) e.getAttribute('tabindex'),
        ];
      }

      expect(stops(0).toSet(), {'0'});
      expect(stops(1).toSet(), {'-1'});
      state.move(1);
      expect(stops(0).toSet(), {'-1'});
      expect(stops(1).toSet(), {'0'});
    });

    test('focus on a row selects it; focus in the list follows the selection', () async {
      await mount([mark(1), mark(2), mark(3)]);
      final rows = $$<HTMLElement>('.row', within: root);
      focus(rows[1]);
      expect(state.selected.value, 1);
      final button = rows[2].querySelector('button.edit')! as HTMLElement;
      focus(button);
      expect(state.selected.value, 2);
      expect(document.activeElement, button, reason: 'focus stays on what was focused in the row');
      state.move(-1);
      expect(document.activeElement, rows[1]);
      expect(rows[1].classList.contains('selected'), isTrue);
    });

    test('focus stays on the selected row when the list is redrawn', () async {
      await mount([mark(1), mark(2)]);
      focus($<HTMLElement>('.row.selected', within: root));
      await state.toggleFavorite(state.current.value!);
      await pumpQueue();
      expect(document.activeElement, $<HTMLElement>('.row.selected', within: root));
      expect(server[2].favorite, isTrue);
    });

    test('a dialog that closes over a redrawn row gives focus to the selected row', () async {
      await mount([mark(1), mark(2)]);
      final dialog = el<HTMLDialogElement>('dialog', children: [el('button', text: 'OK')]);
      root.appendChild(dialog);
      focus($<HTMLElement>('.row.selected', within: root));
      dialog.showModal();
      await state.toggleFavorite(state.current.value!);
      await pumpQueue();
      dialog.close();
      await pumpQueue();
      expect(document.activeElement, $<HTMLElement>('.row.selected', within: root));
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

    test('a tag narrows the list and heads it; its button drops it', () async {
      await mount([
        mark(1, tags: ['dev']),
        mark(2),
      ], route: const Route(view: View.favorites));
      expect($<HTMLElement>('.list-head h1', within: root).textContent, 'Favorites');
      state.go(const Route());
      await pumpQueue();
      click($('button.tag[data-tag="dev"]', within: root));
      await pumpQueue();
      expect(state.route.value.tag, 'dev');
      expect(titles(), ['example.com/1']);
      expect($<HTMLElement>('.list-head .crumb', within: root).textContent, 'All bookmarks');
      expect($<HTMLElement>('.list-head h1', within: root).textContent, 'dev');
      click($('button.untag', within: root));
      await pumpQueue();
      expect(titles(), hasLength(2));
      expect($$<HTMLElement>('button.untag', within: root), isEmpty);
    });

    test('the first page only, and a line that says more match', () async {
      server = FakeServer([for (var i = 1; i <= 3; i++) mark(i)]);
      state = AppState(Api(server.send), pageSize: 2);
      scope
        ..add(state.dispose)
        ..add(mountList(root, state, onEdit: (_) {}));
      state.start(const Route());
      await pumpQueue();
      expect(titles(), hasLength(2));
      final cut = $<HTMLElement>('.cut', within: root);
      expect(cut.textContent, 'The newest 2 of 3. Search or pick a tag to narrow it.');
      expect(cut.hidden, isFalse);
      expect($$<HTMLElement>('.more', within: root), isEmpty);
      state.go(const Route(text: 'example.com/3'));
      await pumpQueue();
      expect(cut.hidden, isTrue);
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
    var helped = 0;

    Future<void> mount(List<Bookmark> marks) async {
      opened.clear();
      edited.clear();
      helped = 0;
      search = el('input', attrs: {'type': 'search'});
      root.appendChild(search);
      await setUpState(marks);
      scope.add(
        bindKeys(
          state,
          search: search,
          open: (b) => opened.add(b.id.value),
          edit: (b) => edited.add(b.id.value),
          help: () => helped++,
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

    test('f, t and d act on the selection; nothing fires under a modal dialog', () async {
      await mount([mark(1), mark(2)]);
      press(root, 'f');
      press(root, 't');
      await pumpQueue();
      expect((server[2].favorite, server[2].toRead), (true, true));
      final dialog = el<HTMLDialogElement>('dialog');
      root.appendChild(dialog);
      dialog.showModal();
      press(dialog, 'd');
      await pumpQueue();
      expect(server[2].isDeleted, isFalse);
      dialog.close();
      press(root, 'd');
      await pumpQueue();
      expect(server[2].isDeleted, isTrue);
    });

    test('letters work with focus on a link or button of a row; Enter presses it', () async {
      await mount([mark(1), mark(2)]);
      scope.add(mountList(root, state, onEdit: (_) {}));
      final tag = $<HTMLElement>('.row.selected a.title', within: root);
      focus(tag);
      press(tag, 'j');
      expect(state.selected.value, 1);
      final button = $<HTMLElement>('.row.selected button.edit', within: root);
      focus(button);
      press(button, 'e');
      expect(edited, [1]);
      press(button, 'Enter');
      expect(opened, isEmpty, reason: 'Enter belongs to the focused button');
    });

    test('? asks for the shortcuts', () async {
      await mount([mark(1)]);
      press(root, '?');
      expect(helped, 1);
      press(search, '?');
      expect(helped, 1, reason: 'typed in the search field');
    });
  });

  group('help', () {
    test('lists the shortcuts; ?, Escape and Close close it', () {
      final help = KeyHelp(root);
      scope.add(help.dispose);
      help.open();
      expect(help.isOpen, isTrue);
      expect($$<HTMLElement>('dialog.help h3', within: root).map((h) => h.textContent), [
        for (final (title, _) in keyGroups) title,
      ]);
      expect($$<HTMLElement>('dialog.help dt', within: root), hasLength(keyGroups.expand((g) => g.$2).length));
      press($('dialog.help', within: root), '?');
      expect(help.isOpen, isFalse);
      help.open();
      click($('dialog.help button.close', within: root));
      expect(help.isOpen, isFalse);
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
    test('the sidebar shows the views with counts and switches them', () async {
      await setUpState([mark(1, favorite: true), mark(2)]);
      scope.add(mountSidebar(root, state));
      await pumpQueue();
      final favorites = $<HTMLAnchorElement>('.views a[data-view="favorites"]', within: root);
      expect(favorites.querySelector('.n')!.textContent, '1');
      expect(favorites.getAttribute('href'), '?view=favorites');
      expect($('a[data-view=""]', within: root).getAttribute('aria-current'), 'page');
      click(favorites);
      expect(state.route.value.view, View.favorites);
      expect(favorites.getAttribute('aria-current'), 'page');
      expect($<HTMLElement>('.tag-box a[data-view="tags"]', within: root).textContent, 'Manage');
      expect($$<HTMLElement>('a[data-view="bookmarklet"]', within: root), hasLength(1));
    });

    test('the sidebar lists tags by use; a tag picks it, again drops it', () async {
      await setUpState([
        mark(1, tags: ['a', 'b']),
        mark(2, tags: ['b']),
      ]);
      scope.add(mountSidebar(root, state));
      await pumpQueue();
      List<String> names() => [for (final n in $$<HTMLElement>('.side-tags .name', within: root)) n.textContent!];
      expect(names(), ['b', 'a']);
      expect($<HTMLElement>('.side-tags button[data-tag="b"] .n', within: root).textContent, '2');
      final b = $<HTMLElement>('.side-tags button[data-tag="b"]', within: root);
      click(b);
      expect(state.route.value.tag, 'b');
      expect(b.getAttribute('aria-pressed'), 'true');
      click(b);
      expect(state.route.value.tag, isNull);
      expect(b.getAttribute('aria-pressed'), 'false');

      state.go(const Route(view: View.bookmarklet));
      click($('.side-tags button[data-tag="a"]', within: root));
      expect((state.route.value.view, state.route.value.tag), (View.all, 'a'), reason: 'tags list bookmarks');
    });

    test('the tag filter narrows the tags; Escape empties it first', () async {
      await setUpState([
        mark(1, tags: ['dart', 'css']),
      ], route: const Route(tag: 'css'));
      scope.add(mountSidebar(root, state));
      await pumpQueue();
      final filter = $<HTMLInputElement>('.tag-filter', within: root);
      expect(filter.placeholder, 'Filter 2 tags');
      filter
        ..value = 'da'
        ..dispatchEvent(Event('input'));
      expect([for (final n in $$<HTMLElement>('.side-tags .name', within: root)) n.textContent], ['dart']);
      filter
        ..value = 'zz'
        ..dispatchEvent(Event('input'));
      expect($<HTMLElement>('.side-tags .none', within: root).textContent, 'No tag matches.');
      final escape = KeyboardEvent('keydown', KeyboardEventInit(key: 'Escape', bubbles: true, cancelable: true));
      filter.dispatchEvent(escape);
      expect((filter.value, escape.defaultPrevented), ('', true));
      expect($$<HTMLElement>('.side-tags .name', within: root), hasLength(2));
      final again = KeyboardEvent('keydown', KeyboardEventInit(key: 'Escape', bubbles: true, cancelable: true));
      filter.dispatchEvent(again);
      expect(again.defaultPrevented, isFalse, reason: 'an empty filter leaves Escape to the page');
    });

    test('focus stays on a sidebar tag when the tags are reloaded', () async {
      await setUpState([
        mark(1, tags: ['a']),
      ]);
      scope.add(mountSidebar(root, state));
      await pumpQueue();
      focus($<HTMLElement>('.side-tags button[data-tag="a"]', within: root));
      state.tags.value = [...state.tags.value];
      expect(document.activeElement, $<HTMLElement>('.side-tags button[data-tag="a"]', within: root));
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
