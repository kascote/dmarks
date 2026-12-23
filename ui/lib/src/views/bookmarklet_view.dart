import 'package:domkit/domkit.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import '../state/bookmarklet.dart';

/// The bookmarklet page in [root]: the two bookmarklets for the server at
/// [origin], to drag to the bookmarks bar, and how to install them.
/// Clicking one here does nothing but say to drag it (this page's
/// Content-Security-Policy would block it anyway).
Dispose mountBookmarklet(Element root, String origin) {
  final hint = el<HTMLElement>('p', classes: ['hint'], attrs: {'role': 'status'});
  replaceChildren(root, [
    el('h2', text: 'Bookmarklet'),
    el(
      'p',
      text: 'Save the page you are on from any browser: drag a button to your bookmarks bar, then click it there.',
    ),
    el(
      'div',
      classes: ['bookmarklets'],
      children: [
        _link('+ dmarks', bookmarklet(origin), 'Opens a form to save the page, with its title and any selected text.'),
        _link(
          '+ read later',
          bookmarklet(origin, later: true),
          'The same form, marked to read later; press Enter to save.',
        ),
      ],
    ),
    hint,
    el('h3', text: 'Installing'),
    el(
      'ul',
      children: [
        _item([_kbd('Cmd+Shift+B'), ' shows the bookmarks bar in Chrome and Firefox.']),
        _item(['Drag a button above onto the bar, and rename it if you like.']),
        _item(['Both open ', el('code', text: origin), '. If dmarks moves to another port, install them again.']),
      ],
    ),
    el('h3', text: 'Using'),
    el(
      'ul',
      children: [
        _item([_kbd('Enter'), ' saves and closes the form; ', _kbd('Esc'), ' closes it without saving.']),
        _item(['A page saved already opens as it is, to edit its tags; one in the trash is restored on save.']),
        _item(['Only http and https pages can be saved; browsers do not run bookmarklets on their own pages.']),
      ],
    ),
  ]);
  return delegate(root, 'click', 'a.bookmarklet', (event, _) {
    event.preventDefault();
    hint.textContent = 'Drag the button to your bookmarks bar; clicking it here does nothing.';
  });
}

HTMLElement _link(String label, String code, String what) => el(
  'div',
  children: [
    el('a', classes: ['bookmarklet'], attrs: {'href': code, 'title': 'Drag to your bookmarks bar'}, text: label),
    el('p', text: what),
  ],
);

/// A list item of text ([String]s) and elements.
HTMLElement _item(List<Object> parts) => el(
  'li',
  children: [
    for (final p in parts)
      if (p is String) text(p) else p as Node,
  ],
);

HTMLElement _kbd(String keys) => el('kbd', text: keys);
