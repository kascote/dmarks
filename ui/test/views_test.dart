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

void press(EventTarget target, String key, {bool shift = false, bool mod = false}) => target.dispatchEvent(
  KeyboardEvent(
    'keydown',
    KeyboardEventInit(
      key: key,
      shiftKey: shift,
      metaKey: mod && _mac,
      ctrlKey: mod && !_mac,
      bubbles: true,
      cancelable: true,
    ),
  ),
);

final bool _mac = Shortcuts().mac;

int retagged = 0;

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
      retagged = 0;
      await setUpState(marks, route: route);
      scope.add(mountList(root, state, onEdit: edited.add, onRetag: () => retagged++));
    }

    test('renders rows with page text as text, never markup', () async {
      await mount([
        mark(1, title: '<b>bold</b>', description: '<img src=x onerror=alert(1)>', tags: ['dev']),
        mark(2, url: 'https://xn--bcher-kva.example/'),
      ]);
      expect(titles(), ['bücher.example', '<b>bold</b>']);
      expect(root.querySelector('b'), isNull);
      expect(root.querySelector('img'), isNull);
      expect(root.querySelector('.desc')!.getAttribute('title'), '<img src=x onerror=alert(1)>');
      expect($<HTMLElement>('.count', within: root).textContent, '2 bookmarks, newest first');
      expect($<HTMLElement>('.list-head h1', within: root).textContent, 'All bookmarks');
      final link = $<HTMLAnchorElement>('.title', within: root);
      expect(link.target, '_blank');
      expect(link.rel, 'noopener noreferrer');
    });

    test('a row shows the site, the full address on hover, its tags and the date by the title', () async {
      await mount([
        mark(1, url: 'https://www.example.com/a/b?c=1', tags: ['dev', 'web']),
      ]);
      final row = $<HTMLElement>('.row', within: root);
      final site = $<HTMLElement>('.meta .url', within: row);
      expect(site.textContent, 'example.com');
      expect(site.getAttribute('title'), 'www.example.com/a/b?c=1');
      expect([for (final t in $$<HTMLElement>('.meta button.tag', within: row)) t.textContent], ['dev', 'web']);
      expect(row.querySelector('.line time'), isNotNull);
      expect(
        [for (final b in $$<HTMLElement>('.line .actions button', within: row)) b.getAttribute('data-action')],
        ['delete', 'edit', 'toread', 'favorite'],
        reason: 'trash is furthest from the marks by the date',
      );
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

    test('each tag clicked narrows the list and heads it; its button drops it', () async {
      await mount([
        mark(1, tags: ['dev', 'web']),
        mark(2, tags: ['dev']),
        mark(3),
      ], route: const Route(view: View.favorites));
      expect($<HTMLElement>('.list-head h1', within: root).textContent, 'Favorites');
      state.go(const Route());
      await pumpQueue();
      click($('.row[data-id="1"] button.tag[data-tag="dev"]', within: root));
      await pumpQueue();
      expect(titles(), ['example.com/2', 'example.com/1']);
      click($('.row[data-id="1"] button.tag[data-tag="web"]', within: root));
      await pumpQueue();
      expect(state.route.value.tags, ['dev', 'web']);
      expect(titles(), ['example.com/1']);
      expect($<HTMLElement>('.list-head .crumb', within: root).textContent, 'All bookmarks');
      expect($<HTMLElement>('.list-head h1', within: root).textContent, 'dev+web');
      final buttons = $$<HTMLElement>('button.untag', within: root);
      expect(
        [for (final b in buttons) b.getAttribute('aria-label')],
        ['Remove the tag dev', 'Remove the tag web (Esc)'],
      );
      click(buttons.first);
      await pumpQueue();
      expect(state.route.value.tags, ['web']);
      click($('button.untag', within: root));
      await pumpQueue();
      expect(titles(), hasLength(3));
      expect($$<HTMLElement>('button.untag', within: root), isEmpty);
    });

    test('the first page only, and a line that says more match', () async {
      server = FakeServer([for (var i = 1; i <= 3; i++) mark(i)]);
      state = AppState(Api(server.send), pageSize: 2);
      scope
        ..add(state.dispose)
        ..add(mountList(root, state, onEdit: (_) {}, onRetag: () {}));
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

    test('a box checks its row, Shift checks a range; the bar acts on them all', () async {
      await mount([for (var i = 1; i <= 4; i++) mark(i, favorite: i == 4)]);
      HTMLInputElement box(int id) => $<HTMLInputElement>('.row[data-id="$id"] input.pick', within: root);
      final bar = $<HTMLElement>('.selection.bulk', within: root);
      expect(bar.hidden, isTrue);
      click(box(4));
      box(2).dispatchEvent(MouseEvent('click', MouseEventInit(shiftKey: true, bubbles: true, cancelable: true)));
      List<String> checkedRows() => [for (final r in $$<HTMLElement>('.row.checked', within: root)) r.dataset['id']];
      expect(checkedRows(), ['4', '3', '2']);
      expect([box(4).checked, box(1).checked], [true, false]);
      expect(bar.hidden, isFalse);
      expect($<HTMLElement>('strong', within: bar).textContent, '3 checked');
      final every = $<HTMLElement>('button.every', within: bar);
      expect((every.hidden, every.textContent), (false, 'Check all 4'));
      final favorite = $<HTMLElement>('button.favorite', within: bar);
      expect(favorite.textContent, 'Favoritef');
      click(favorite);
      await pumpQueue();
      expect([for (var i = 1; i <= 4; i++) server[i].favorite], [false, true, true, true]);
      expect(favorite.textContent, 'Unfavoritef', reason: 'every one checked is one now');
      expect(checkedRows(), ['4', '3', '2'], reason: 'the list was loaded again; the checks stay');

      click(every);
      expect($<HTMLElement>('strong', within: bar).textContent, 'All 4 checked');
      expect(every.hidden, isTrue);
      click($('button.retag', within: bar));
      expect(retagged, 1);
      click($('button.clear', within: bar));
      expect(bar.hidden, isTrue);
      expect(checkedRows(), isEmpty);
    });

    test('in the trash the bar only restores', () async {
      await mount([mark(1, deleted: true), mark(2, deleted: true)], route: const Route(view: View.trash));
      click($('.row[data-id="1"] input.pick', within: root));
      final bar = $<HTMLElement>('.selection.bulk', within: root);
      final shown = [
        for (final b in $$<HTMLElement>('button', within: bar))
          if (!b.hasAttribute('hidden')) b.getAttribute('data-bulk'),
      ];
      expect(shown, ['every', 'restore', 'clear']);
      click($('button.restore', within: bar));
      await pumpQueue();
      expect(server[1].isDeleted, isFalse);
      expect(titles(), ['example.com/2']);
      expect(bar.hidden, isTrue);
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
      retagged = 0;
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
          retag: () => retagged++,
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

    test('x checks, Shift moves checking, ⌘/Ctrl A checks every match', () async {
      await mount([mark(1), mark(2), mark(3), mark(4)]);
      List<int> checked() => [for (final id in state.checks.ids.value) id.value]..sort();
      press(root, 'x');
      expect(checked(), [4]);
      press(root, 'J', shift: true);
      press(root, 'ArrowDown', shift: true);
      expect(checked(), [2, 3, 4]);
      expect(state.selected.value, 2);
      press(root, 'x');
      expect(checked(), [3, 4]);
      press(root, 'a', mod: true);
      expect(state.checks.every.value, isTrue);
      press(search, 'a', mod: true);
      expect(state.checks.every.value, isTrue, reason: 'in the search field it selects the text');
    });

    test('while some are checked f, t, d and # act on them; Escape unchecks first', () async {
      await mount([mark(1), mark(2), mark(3)]);
      state.checks
        ..toggle(const BookmarkId(1))
        ..toggle(const BookmarkId(2));
      press(root, 'f');
      await pumpQueue();
      expect([server[1].favorite, server[2].favorite, server[3].favorite], [true, true, false]);
      press(root, 't');
      await pumpQueue();
      expect([server[1].toRead, server[3].toRead], [true, false]);
      press(root, '#');
      expect(retagged, 1);
      state.type('example');
      press(root, 'Escape');
      expect(state.checks.any.value, isFalse);
      expect(state.route.value.text, 'example', reason: 'the checks go first');
      press(root, '#');
      expect(retagged, 1, reason: 'nothing checked');
      state.checks.toggle(const BookmarkId(3));
      press(root, 'd');
      await pumpQueue();
      expect(server[3].isDeleted, isTrue);
      expect(server[2].isDeleted, isFalse);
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

    test('Escape then drops the picked tags, last first', () async {
      await mount([
        mark(1, tags: ['a', 'b']),
        mark(2, tags: ['a']),
      ]);
      state.go(const Route(text: 'x', tags: ['a', 'b']));
      for (final expected in [
        ['a', 'b'],
        ['a'],
        <String>[],
      ]) {
        press(root, 'Escape');
        expect(state.route.value.text, '');
        expect(state.route.value.tags, expected);
      }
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
      scope.add(mountList(root, state, onEdit: (_) {}, onRetag: () {}));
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

  group('retag dialog', () {
    late RetagDialog dialog;
    Future<void> mount(List<Bookmark> marks) async {
      await setUpState(marks);
      dialog = RetagDialog(root, state);
      scope.add(dialog.dispose);
    }

    HTMLElement row(String tag) => $<HTMLElement>('.trow[data-tag="$tag"]', within: root);
    String summary() => $<HTMLElement>('dialog.retag .summary', within: root).textContent!;
    HTMLButtonElement ok() => $<HTMLButtonElement>('dialog.retag .primary', within: root);

    test('a tag on some goes on all, then off, then as it was; a new one goes on all', () async {
      await mount([
        mark(1, tags: ['a', 'b']),
        mark(2, tags: ['a']),
        mark(3, tags: ['c']),
      ]);
      state.checks
        ..toggle(const BookmarkId(1))
        ..toggle(const BookmarkId(2));
      final done = dialog.open();
      expect(dialog.isOpen, isTrue);
      expect($<HTMLElement>('dialog.retag h2', within: root).textContent, 'Tags of 2 bookmarks');
      expect([for (final r in $$<HTMLElement>('.trow', within: root)) r.dataset['tag']], ['a', 'b']);
      expect([row('a').getAttribute('aria-checked'), row('b').getAttribute('aria-checked')], ['true', 'mixed']);
      expect(ok().disabled, isTrue);

      click(row('b'));
      expect((row('b').getAttribute('aria-checked'), summary()), ('true', 'Adds “b” to 1.'));
      click(row('b'));
      expect((row('b').getAttribute('aria-checked'), summary()), ('false', 'Removes “b” from 1.'));
      click(row('b'));
      expect((row('b').getAttribute('aria-checked'), summary()), ('mixed', ''));
      click(row('a'));
      expect(row('a').getAttribute('aria-checked'), 'false', reason: 'on all: off next');

      final input = $<HTMLInputElement>('dialog.retag input', within: root)..value = 'a, b';
      press(input, 'Enter');
      expect($<HTMLElement>('dialog.retag .form-error', within: root).textContent, isNotEmpty);
      input.value = ' New ';
      press(input, 'Enter');
      expect(row('new').getAttribute('aria-checked'), 'true');
      expect($<HTMLElement>('.of', within: row('new')).textContent, 'new');
      expect(summary(), 'Adds “new” to 2. Removes “a” from 2.');
      expect(ok().textContent, 'Change 2 bookmarks');

      press($('dialog.retag', within: root), 'Enter', mod: true);
      await done;
      await pumpQueue();
      expect(dialog.isOpen, isFalse);
      expect(
        [server[1].tags, server[2].tags, server[3].tags],
        [
          ['b', 'new'],
          ['new'],
          ['c'],
        ],
      );
      expect(state.notice.value!.text, 'Changed the tags of 2 bookmarks');
    });

    test('with every match checked it counts them all; Cancel changes nothing', () async {
      await mount([
        mark(1, tags: ['a']),
        mark(2, tags: ['a', 'b']),
      ]);
      state.checks.checkEvery();
      final done = dialog.open();
      expect($<HTMLElement>('.of', within: row('a')).textContent, '2 of 2');
      expect($<HTMLElement>('.of', within: row('b')).textContent, '1 of 2');
      click(row('a'));
      click($('dialog.retag .buttons button:not(.primary)', within: root));
      await done;
      expect(server[1].tags, ['a']);
    });
  });

  group('tags view', () {
    late Prompt prompt;
    late MergeDialog merge;
    Future<void> mount(List<Bookmark> marks) async {
      await setUpState(marks, route: const Route(view: View.tags));
      final view = el<HTMLElement>('section');
      root.appendChild(view);
      prompt = Prompt(root);
      merge = MergeDialog(root);
      scope
        ..add(prompt.dispose)
        ..add(merge.dispose)
        ..add(mountTags(view, state, prompt, merge, storage: window.sessionStorage));
    }

    List<String> names() => [
      for (final b in $$<HTMLElement>('.tag-table button.tag-name', within: root)) b.textContent!,
    ];
    HTMLElement row(String tag) =>
        $$<HTMLElement>('.tag-table tbody tr', within: root).firstWhere((r) => r.getAttribute('data-tag') == tag);
    void check(String tag) => click(row(tag).querySelector('input.pick')!);

    group('look-alikes', () {
      setUp(() => window.sessionStorage.removeItem(notAlikeKey));
      final alike = [
        mark(1, tags: ['js', 'tools']),
        mark(2, tags: ['tools', 'javascript']),
        mark(3, tags: ['tool', 'javascript']),
        mark(4, tags: ['rust']),
      ];
      HTMLElement section() => $<HTMLElement>('section.alike', within: root);
      List<List<String>> groups() => [
        for (final li in $$<HTMLElement>('.alike-groups li', within: root))
          [for (final b in $$<HTMLElement>('button.alike-tag', within: li)) b.dataset['tag']],
      ];
      HTMLElement group(String tag) =>
          $<HTMLElement>('.alike-groups button.alike-tag[data-tag="$tag"]', within: root).closest('li')! as HTMLElement;

      test('groups the tags that look alike, the most used first (then by name), and why', () async {
        await mount(alike);
        expect(section().hidden, isFalse);
        expect(groups(), [
          ['javascript', 'js'],
          ['tools', 'tool'],
        ]);
        expect($<HTMLElement>('.alike-head .n', within: root).textContent, '2 groups');
        expect(
          [for (final w in $$<HTMLElement>('.alike-groups .why', within: root)) w.textContent],
          ['other name', 'plural'],
        );
        expect($<HTMLElement>('button.merge', within: group('tools')).textContent, 'Merge into tools');
        state.type('jav');
        await pumpQueue();
        expect(groups(), [
          ['javascript', 'js'],
        ], reason: 'the search narrows them too');
      });

      test('merge goes into the most used, or the one clicked', () async {
        await mount(alike);
        click($('button.alike-tag[data-tag="js"]', within: root));
        final js = group('js');
        expect($<HTMLElement>('button.merge', within: js).textContent, 'Merge into js');
        expect($<HTMLElement>('button.alike-tag[data-tag="js"]', within: js).getAttribute('aria-pressed'), 'true');
        click($('button.merge', within: js));
        await pumpQueue();
        expect(
          [server[1].tags, server[2].tags, server[3].tags],
          [
            ['js', 'tools'],
            ['js', 'tools'],
            ['js', 'tool'],
          ],
        );
        expect(groups(), [
          ['tools', 'tool'],
        ]);
        click($('button.merge', within: group('tools')));
        await pumpQueue();
        expect(server[3].tags, ['js', 'tools']);
        expect(section().hidden, isTrue);
      });

      test('Not the same hides a group, and is remembered', () async {
        await mount(alike);
        click($('button.dismiss', within: group('tool')));
        expect(groups(), [
          ['javascript', 'js'],
        ]);
        expect(window.sessionStorage.getItem(notAlikeKey), r'["tool\ntools"]');
        scope.dispose();
        scope = Disposer();
        replaceChildren(root, const []);
        await mount(alike);
        expect(groups(), [
          ['javascript', 'js'],
        ]);
      });

      test('past five groups, the rest wait behind Show more', () async {
        await mount([
          for (final (i, w) in ['book', 'game', 'note', 'link', 'font', 'icon', 'song'].indexed)
            mark(i + 1, tags: [w, '${w}s']),
        ]);
        expect(groups(), hasLength(5));
        final more = $<HTMLElement>('.alike .more', within: root);
        expect(more.textContent, 'Show 2 more groups');
        click(more);
        expect(groups(), hasLength(7));
        expect(more.hidden, isTrue);
      });
    });

    test('a table of tags by name, with their bookmarks, company and last use', () async {
      await mount([
        mark(1, tags: ['b', 'a']),
        mark(2, tags: ['b', 'c']),
        mark(3),
      ]);
      expect(names(), ['a', 'b', 'c']);
      expect($<HTMLElement>('.list-head .count', within: root).textContent, '3 tags on 3 bookmarks · 1 have none');
      final b = row('b');
      expect(b.querySelector('td.n')!.textContent, '2');
      expect(b.querySelector('.often')!.textContent, 'a, c');
      expect(b.querySelector('.last time'), isNotNull);
      expect($('th[data-by="name"]', within: root).getAttribute('aria-sort'), 'ascending');
    });

    test('a column heading sorts by it; again flips it; the search narrows', () async {
      await mount([
        mark(1, tags: ['a', 'b']),
        mark(2, tags: ['b']),
        mark(3, tags: ['c']),
      ]);
      click($('button[data-sort="count"]', within: root));
      expect(names(), ['b', 'a', 'c']);
      expect($('th[data-by="count"]', within: root).getAttribute('aria-sort'), 'descending');
      expect($('th[data-by="name"]', within: root).hasAttribute('aria-sort'), isFalse);
      click($('button[data-sort="count"]', within: root));
      expect(names(), ['a', 'c', 'b']);
      click($('button[data-sort="last"]', within: root));
      expect(names(), ['c', 'b', 'a'], reason: 'c is on the newest bookmark; b and a tie, by name');
      state.type('a');
      expect(names(), ['a']);
      state.type('zz');
      expect($<HTMLElement>('.empty', within: root).textContent, 'No tag matches.');
    });

    test('rename asks for the new name', () async {
      await mount([
        mark(1, tags: ['old']),
      ]);
      click($('.tag-table button.rename', within: root));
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
      click($('.tag-table button.delete', within: root));
      click($$<HTMLButtonElement>('dialog.prompt button', within: root).first);
      await pumpQueue();
      expect(names(), ['x']);
      click($('.tag-table button.delete', within: root));
      $<HTMLFormElement>('dialog.prompt form', within: root).requestSubmit();
      await pumpQueue();
      expect(names(), isEmpty);
    });

    test('checked tags show in a bar; the header box checks every tag shown', () async {
      await mount([
        mark(1, tags: ['a', 'b', 'c']),
      ]);
      final bar = $<HTMLElement>('.selection', within: root);
      final all = $<HTMLInputElement>('thead input', within: root);
      expect(bar.hidden, isTrue);
      check('b');
      expect(bar.hidden, isFalse);
      expect(bar.querySelector('strong')!.textContent, '1 tag checked');
      expect((bar.querySelector('button.merge')! as HTMLButtonElement).disabled, isTrue);
      expect((all.checked, all.indeterminate), (false, true));
      click(all);
      expect(bar.querySelector('.names')!.textContent, 'a, b, c');
      expect((all.checked, all.indeterminate), (true, false));
      click(bar.querySelector('button.clear')!);
      expect(bar.hidden, isTrue);
      expect(row('a').classList.contains('picked'), isFalse);
    });

    test('merge asks which name stays, the most used first, or a new one', () async {
      await mount([
        mark(1, tags: ['dart', 'dartlang']),
        mark(2, tags: ['dart']),
        mark(3, tags: ['go']),
      ]);
      check('dartlang');
      check('dart');
      click($('.selection button.merge', within: root));
      expect(merge.isOpen, isTrue);
      final radios = $$<HTMLInputElement>('dialog.merge input[type="radio"]', within: root);
      expect([for (final r in radios) r.value], ['dart', 'dartlang', '']);
      expect(radios.first.checked, isTrue);
      expect($<HTMLElement>('dialog.merge .summary', within: root).textContent, contains('“dartlang” goes away'));
      final ok = $<HTMLButtonElement>('dialog.merge button.primary', within: root);
      expect(ok.textContent, 'Merge into dart');

      final name = $<HTMLInputElement>('dialog.merge input[type="text"]', within: root);
      focus(name);
      name
        ..value = 'Dart Lang'
        ..dispatchEvent(Event('input'));
      expect(radios.last.checked, isTrue);
      expect(ok.textContent, 'Merge into dart lang');
      ok.form!.requestSubmit();
      await pumpQueue();
      expect(merge.isOpen, isFalse);
      expect(names(), ['dart lang', 'go']);
      expect(server[1].tags, ['dart lang']);
      expect($<HTMLElement>('.selection', within: root).hidden, isTrue);
      expect(state.notice.value!.text, 'Merged 2 tags into “dart lang”');
    });

    test('a bad new name keeps the merge dialog open and says why', () async {
      await mount([
        mark(1, tags: ['a', 'b']),
      ]);
      check('a');
      check('b');
      click($('.selection button.merge', within: root));
      final name = $<HTMLInputElement>('dialog.merge input[type="text"]', within: root);
      focus(name);
      name
        ..value = 'x,y'
        ..dispatchEvent(Event('input'));
      name.form!.requestSubmit();
      expect(merge.isOpen, isTrue);
      expect($<HTMLElement>('dialog.merge .form-error', within: root).textContent, isNotEmpty);
      click($$<HTMLButtonElement>('dialog.merge button', within: root).first);
      expect(merge.isOpen, isFalse);
      expect(names(), ['a', 'b']);
    });

    test('delete the checked tags after asking', () async {
      await mount([
        mark(1, tags: ['a', 'b', 'c']),
      ]);
      check('a');
      check('c');
      click($('.selection button.delete', within: root));
      expect($<HTMLElement>('dialog.prompt h2', within: root).textContent, 'Delete 2 tags');
      $<HTMLFormElement>('dialog.prompt form', within: root).requestSubmit();
      await pumpQueue();
      expect(names(), ['b']);
      expect(state.notice.value!.text, 'Deleted 2 tags');
    });

    test('focus and checks survive a reload of the tags', () async {
      await mount([
        mark(1, tags: ['a', 'b']),
      ]);
      check('b');
      final box = row('b').querySelector('input.pick')! as HTMLElement;
      focus(box);
      state.tags.value = [...state.tags.value];
      final again = row('b').querySelector('input.pick')! as HTMLInputElement;
      expect(again, isNot(same(box)));
      expect(document.activeElement, again);
      expect(again.checked, isTrue);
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

    test('the sidebar lists the tags of the bookmarks listed; a tag narrows, again widens', () async {
      await setUpState([
        mark(1, tags: ['a', 'b']),
        mark(2, tags: ['b', 'c']),
        mark(3, tags: ['c']),
      ]);
      scope.add(mountSidebar(root, state));
      await pumpQueue();
      HTMLElement tag(String name) => $<HTMLElement>('.side-tags button[data-tag="$name"]', within: root);
      List<String> names() => [for (final n in $$<HTMLElement>('.side-tags .name', within: root)) n.textContent!];
      List<String> counts() => [for (final n in $$<HTMLElement>('.side-tags .n', within: root)) n.textContent!];
      expect(names(), ['b', 'c', 'a']);
      expect(counts(), ['2', '2', '1']);

      click(tag('c'));
      await pumpQueue();
      expect(state.route.value.tags, ['c']);
      expect(names(), ['c', 'b'], reason: 'the picked first, then the tags on c bookmarks');
      expect(counts(), ['2', '1']);
      expect(tag('c').getAttribute('aria-pressed'), 'true');
      click(tag('b'));
      await pumpQueue();
      expect(state.route.value.tags, ['c', 'b']);
      expect(names(), ['c', 'b']);
      expect([tag('c'), tag('b')].map((b) => b.getAttribute('aria-pressed')), ['true', 'true']);
      click(tag('c'));
      await pumpQueue();
      expect(state.route.value.tags, ['b']);
      expect(names(), ['b', 'a', 'c']);

      state.go(const Route(view: View.bookmarklet));
      await pumpQueue();
      expect(names(), ['b', 'c', 'a'], reason: 'off a list, every tag, by use then name');
      click(tag('a'));
      expect(state.route.value.view, View.all, reason: 'a tag starts a list');
      expect(state.route.value.tags, ['a']);
    });

    test('the tag filter narrows the tags; Escape empties it first', () async {
      await setUpState([
        mark(1, tags: ['dart', 'css']),
      ]);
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
      scope.add(mountToast(root, state.notices));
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
