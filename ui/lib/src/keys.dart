import 'dart:async';

import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import 'state/route.dart';
import 'state/state.dart';

/// The keyboard map for the shortcuts overlay: groups of `(keys, what
/// they do)`, each key of `keys` separated by a space.
const keyGroups = [
  (
    'Find and move',
    [
      ('/', 'Search'),
      ('↑ ↓', 'Next, previous bookmark'),
      ('j k', 'The same'),
      ('Esc', 'Clear the search, then the tags, last first'),
      ('?', 'This list'),
    ],
  ),
  (
    'The selected bookmark',
    [
      ('Enter', 'Open'),
      ('o', 'Open'),
      ('e', 'Edit'),
      ('f', 'Favorite'),
      ('t', 'To read'),
      ('d', 'Move to trash'),
      ('r', 'Restore, in the trash'),
    ],
  ),
  (
    'Checked bookmarks',
    [
      ('x', 'Check or uncheck the selected one'),
      ('⇧↓ ⇧↑', 'Check while moving'),
      ('⌘/Ctrl A', 'Check every match'),
      ('#', 'Change their tags'),
      ('f t d r', 'As above, on all of them'),
      ('Esc', 'Uncheck them all'),
    ],
  ),
];

/// The keyboard: `/` searches; ↑/↓ (or j/k) move the selection, also from
/// the search field; Enter (or o) opens the selected bookmark with [open];
/// e, f, t, d and r edit, favorite, mark to read, delete and restore it;
/// Escape clears the search, then the picked tags one by one, last first,
/// then leaves the field; `?` calls [help].
///
/// x checks the selected bookmark, Shift with ↑/↓ (or j/k) checks while
/// moving, Ctrl/⌘ A checks every match. While any are checked, f, t, d
/// and r act on all of them, # calls [retag], and Escape unchecks them
/// first.
///
/// Keys are read from [target] (default: the document). While a modal
/// dialog is open none of them fire: the keys are the dialog's.
Dispose bindKeys(
  AppState state, {
  required HTMLInputElement search,
  required void Function(Bookmark) open,
  required void Function(Bookmark) edit,
  required void Function() help,
  required void Function() retag,
  EventTarget? target,
}) {
  final keys = Shortcuts(target: target);
  void key(String chord, void Function() run, {bool repeat = false}) => keys.register(chord, run, repeat: repeat);
  void withCurrent(void Function(Bookmark) run) {
    if (state.current.peek() case final b?) run(b);
  }

  final checks = state.checks;
  void checkedOr(void Function() all, void Function(Bookmark) one) => checks.any.peek() ? all() : withCurrent(one);
  void extend(int delta) {
    final from = state.current.peek();
    if (from == null) return;
    if (!checks.ids.peek().contains(from.id)) checks.toggle(from.id);
    state.move(delta);
    if (state.current.peek() case final to?) checks.extendTo(to.id);
  }

  void down() => state.move(1);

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
  key('f', () => checkedOr(() => unawaited(state.favoriteChecked()), (b) => unawaited(state.toggleFavorite(b))));
  key('t', () => checkedOr(() => unawaited(state.toReadChecked()), (b) => unawaited(state.toggleToRead(b))));
  key(
    'd',
    () => checkedOr(
      () => _inTrash(state) ? null : unawaited(state.trashChecked()),
      (b) => b.isDeleted ? null : unawaited(state.delete(b)),
    ),
  );
  key(
    'r',
    () => checkedOr(
      () => _inTrash(state) ? unawaited(state.restoreChecked()) : null,
      (b) => b.isDeleted ? unawaited(state.restore(b)) : null,
    ),
  );
  key('x', () => withCurrent((b) => checks.toggle(b.id)));
  for (final chord in ['shift+arrowdown', 'shift+j']) {
    key(chord, () => extend(1), repeat: true);
  }
  for (final chord in ['shift+arrowup', 'shift+k']) {
    key(chord, () => extend(-1), repeat: true);
  }
  keys.register('mod+a', () => _listed(state) ? checks.checkEvery() : null, inTextFields: false);
  key('#', () => checks.any.peek() ? retag() : null);
  key('?', help);
  key('escape', () => _escape(state, search));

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

bool _inTrash(AppState state) => state.route.peek().view == View.trash;

bool _listed(AppState state) => state.route.peek().view.listsBookmarks;

void _escape(AppState state, HTMLInputElement search) {
  final route = state.route.peek();
  if (state.checks.any.peek()) {
    state.checks.clear();
  } else if (route.text.isNotEmpty) {
    search.value = '';
    state.go(route.copyWith(text: ''));
  } else if (route.tags.isNotEmpty && route.view.listsBookmarks) {
    state.dropTag(route.tags.last);
  } else {
    search.blur();
  }
}
