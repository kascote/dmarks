@TestOn('browser')
library;

import 'package:dmarks_ui/dmarks_ui.dart';
import 'package:domkit/domkit.dart';
import 'package:test/test.dart';
import 'package:web/web.dart';

import 'support/fake_server.dart';

void main() {
  late HTMLElement page;
  late String url;
  setUp(() {
    url = window.location.href;
    page = el(
      'div',
      children: [
        el('input', id: 'search'),
        el('span', id: 'status'),
        el('aside', id: 'side'),
        el('section', id: 'bookmarks'),
        el('section', id: 'tags'),
        el('section', id: 'bookmarklet'),
        el('button', id: 'help'),
        el('div', id: 'toast'),
      ],
    );
    document.body!.appendChild(page);
  });
  tearDown(() {
    window.history.replaceState(null, '', url);
    page.remove();
  });

  test('starts on the route in the page URL and keeps it', () async {
    window.history.replaceState(null, '', '?q=dart&view=trash');
    final server = FakeServer([mark(1, title: 'dart', deleted: true), mark(2, title: 'dart')]);
    final state = AppState(Api(server.send));
    final dispose = mountApp(state);
    await pumpQueue();
    expect(state.route.value.view, View.trash);
    expect($<HTMLInputElement>('#search').value, 'dart');
    expect(window.location.search, '?q=dart&view=trash');
    expect(state.items.value.single.id.value, 1);

    final length = window.history.length;
    state.go(state.route.value.copyWith(view: View.all));
    expect(window.location.search, '?q=dart');
    expect(window.history.length, length + 1, reason: 'a view change adds a history entry');
    state.type('dart x');
    expect(window.location.search, '?q=dart+x');
    expect(window.history.length, length + 1, reason: 'typing replaces it');
    dispose();
  });

  test('? and the help button open the shortcuts', () async {
    final state = AppState(Api(FakeServer([mark(1)]).send));
    final dispose = mountApp(state);
    await pumpQueue();
    final help = $<HTMLDialogElement>('dialog.help');
    document.body!.dispatchEvent(
      KeyboardEvent('keydown', KeyboardEventInit(key: '?', bubbles: true, cancelable: true)),
    );
    expect(help.open, isTrue);
    help.close();
    $<HTMLElement>('#help').click();
    expect(help.open, isTrue);
    dispose();
  });

  test('the bookmarklet view shows bookmarklets for this server, and hides the list', () async {
    window.history.replaceState(null, '', '?view=bookmarklet');
    final state = AppState(Api(FakeServer([mark(1)]).send));
    final dispose = mountApp(state);
    await pumpQueue();
    expect($<HTMLElement>('#bookmarks').hidden, isTrue);
    expect($<HTMLElement>('#bookmarklet').hidden, isFalse);
    final links = $$<HTMLAnchorElement>('#bookmarklet a.bookmarklet');
    expect(links, hasLength(2));
    expect(links.first.getAttribute('href'), bookmarklet(window.location.origin));
    expect(links.last.getAttribute('href'), contains('later=1'));

    links.first.click();
    expect($<HTMLElement>('#bookmarklet .hint').textContent, contains('Drag'));
    dispose();
  });
}
