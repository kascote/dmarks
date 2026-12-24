@TestOn('browser')
library;

import 'dart:async';

import 'package:dmarks_ui/dmarks_ui.dart';
import 'package:domkit/domkit.dart';
import 'package:observe/observe.dart';
import 'package:test/test.dart';
import 'package:web/web.dart';

import 'support/fake_server.dart';

void main() {
  late HTMLElement page;
  late String url;
  setUp(() {
    url = window.location.href;
    window.history.replaceState(null, '', '/');
    page = el(
      'div',
      children: [
        el('a', classes: ['brand'], attrs: {'href': '/', 'data-route': ''}, text: 'dmarks'),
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

  test('starts on the path route in the page URL and keeps it in sync', () async {
    window.history.replaceState(null, '', '/trash?q=dart');
    final server = FakeServer([mark(1, title: 'dart', deleted: true), mark(2, title: 'dart')]);
    final state = AppState(Api(server.send));
    final dispose = mountApp(state);
    await pumpQueue();
    expect(state.route.value.view, View.trash);
    expect($<HTMLInputElement>('#search').value, 'dart');
    expect(window.location.pathname, '/trash');
    expect(window.location.search, '?q=dart');
    expect(state.items.value.single.id.value, 1);

    final length = window.history.length;
    state.go(state.route.value.copyWith(view: View.all));
    expect(window.location.pathname, '/');
    expect(window.location.search, '?q=dart');
    expect(window.history.length, length + 1, reason: 'a view change adds a history entry');
    state.type('dart x');
    expect(window.location.pathname, '/');
    expect(window.location.search, '?q=dart+x');
    expect(window.history.length, length + 1, reason: 'typing replaces it');

    // Clicking the [data-route] brand link navigates to / in place.
    $<HTMLAnchorElement>('a.brand').click();
    await pumpQueue();
    expect(state.route.value.view, View.all);
    expect(state.route.value.text, isEmpty);
    expect(window.location.pathname, '/');
    expect(window.location.search, isEmpty);

    // Browser Back restores the previous search route via router popstate.
    final popped = _nextPopState();
    window.history.back();
    await popped;
    await pumpQueue();
    expect(state.route.value.text, 'dart x');

    dispose();
  });

  test('redirects legacy ?view= and unknown paths to canonical path URLs', () async {
    window.history.replaceState(null, '', '/?q=dart&view=trash');
    final server = FakeServer([mark(1, title: 'dart', deleted: true)]);
    final state = AppState(Api(server.send));
    final dispose = mountApp(state);
    await pumpQueue();
    expect(state.route.value.view, View.trash);
    expect(state.route.value.text, 'dart');
    expect(window.location.pathname, '/trash');
    expect(window.location.search, '?q=dart');
    dispose();

    window.history.replaceState(null, '', '/unknown?q=dart');
    final state2 = AppState(Api(FakeServer([mark(2, title: 'dart')]).send));
    final dispose2 = mountApp(state2);
    await pumpQueue();
    expect(state2.route.value.view, View.all);
    expect(state2.route.value.text, 'dart');
    expect(window.location.pathname, '/');
    expect(window.location.search, '?q=dart');
    dispose2();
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
    window.history.replaceState(null, '', '/bookmarklet');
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

Future<void> _nextPopState() {
  final done = Completer<void>();
  late Dispose stop;
  stop = on(window, 'popstate', (_) {
    stop();
    if (!done.isCompleted) done.complete();
  });
  return done.future;
}
