import 'dart:async';

import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import 'route.dart';
import 'state.dart';

/// The keyboard map, as `(keys, what it does)`, for the page's hint line.
const keyHints = [
  ('/', 'search'),
  ('↑ ↓', 'move'),
  ('Enter', 'open'),
  ('e', 'edit'),
  ('f', 'favorite'),
  ('t', 'to read'),
  ('d', 'delete'),
  ('r', 'restore'),
  ('Esc', 'clear'),
];

/// The keyboard: `/` searches; ↑/↓ (or j/k) move the selection, also from
/// the search field; Enter (or o) opens the selected bookmark with [open];
/// e, f, t, d and r edit, favorite, mark to read, delete and restore it;
/// Escape clears the search, then the tag filter, then leaves the field.
///
/// Nothing fires while [modal] says a dialog is open. Keys are read from
/// [target] (default: the document).
Dispose bindKeys(
  AppState state, {
  required HTMLInputElement search,
  required void Function(Bookmark) open,
  required void Function(Bookmark) edit,
  required bool Function() modal,
  EventTarget? target,
}) {
  final keys = Shortcuts(target: target);
  void key(String chord, void Function() run, {bool repeat = false}) =>
      keys.register(chord, () => modal() ? null : run(), repeat: repeat);
  void withCurrent(void Function(Bookmark) run) {
    if (state.current.peek() case final b?) run(b);
  }

  void down() {
    if (state.selected.peek() >= state.items.peek().length - 1) unawaited(state.loadMore());
    state.move(1);
  }

  key('/', () {
    search
      ..focus()
      ..select();
  });
  for (final chord in ['arrowdown', 'j']) {
    key(chord, down, repeat: true);
  }
  for (final chord in ['arrowup', 'k']) {
    key(chord, () => state.move(-1), repeat: true);
  }
  key('enter', () => withCurrent(open));
  key('o', () => withCurrent(open));
  key('e', () => withCurrent(edit));
  key('f', () => withCurrent((b) => unawaited(state.toggleFavorite(b))));
  key('t', () => withCurrent((b) => unawaited(state.toggleToRead(b))));
  key('d', () => withCurrent((b) => b.isDeleted ? null : unawaited(state.delete(b))));
  key('r', () => withCurrent((b) => b.isDeleted ? unawaited(state.restore(b)) : null));
  // Not preventDefault: Escape must still close a dialog.
  keys.register('escape', () => modal() ? null : _escape(state, search), preventDefault: false);

  return (Disposer()
        ..add(keys.dispose)
        ..add(on(search, 'input', (_) => state.type(search.value)))
        ..add(on(search, 'keydown', (event) => _searchKey(event as KeyboardEvent, down, state, open))))
      .dispose;
}

/// ↑/↓ and Enter work from the search field, so typing then Enter opens
/// the first match.
void _searchKey(KeyboardEvent e, void Function() down, AppState state, void Function(Bookmark) open) {
  if (e.isComposing || _hasModifier(e)) return;
  switch (e.key) {
    case 'ArrowDown':
      down();
    case 'ArrowUp':
      state.move(-1);
    case 'Enter':
      final b = state.current.peek();
      if (b != null) open(b);
    default:
      return;
  }
  e.preventDefault();
}

bool _hasModifier(KeyboardEvent e) => e.altKey || e.ctrlKey || e.metaKey || e.shiftKey;

void _escape(AppState state, HTMLInputElement search) {
  final route = state.route.peek();
  if (route.text.isNotEmpty) {
    search.value = '';
    state.go(route.copyWith(text: ''));
  } else if (route.tag != null && route.view != View.tags) {
    state.filterByTag(null);
  } else {
    search.blur();
  }
}
