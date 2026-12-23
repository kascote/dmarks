import 'dart:async';
import 'dart:js_interop';

import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import '../icons.dart';
import '../state/format.dart';
import '../state/route.dart';
import '../state/state.dart';
import 'bulk_bar.dart';

/// Renders the bookmark list of [state] into [root]: a heading that says
/// what is shown (the view, or the picked tag with a button to drop it),
/// how many match and in what order, the rows, and, when more match than
/// are shown, a line that says so. There is no paging: a search or a tag
/// narrows the list. Clicking a tag picks it; the row buttons toggle,
/// edit, delete and restore ([onEdit] opens the editor).
///
/// Each row has a box to check it (shift-click checks a range); while any
/// are checked, a bar at the foot acts on them all ([onRetag] asks how to
/// change their tags).
///
/// The list is one stop for Tab: the selected row, then its links and
/// buttons. Focus on a row selects it; while focus is in the list it
/// follows the selection, and it comes back to the selected row when a
/// redraw or a closing dialog would leave it nowhere.
///
/// Every text from a bookmark goes in as text, never as markup.
Dispose mountList(
  Element root,
  AppState state, {
  required void Function(Bookmark) onEdit,
  required void Function() onRetag,
}) {
  final title = el<HTMLElement>('div', classes: ['list-title']);
  final count = el<HTMLElement>('p', classes: ['count'], attrs: {'aria-live': 'polite'});
  final error = el<HTMLElement>('p', classes: ['error'], attrs: {'role': 'alert'});
  final list = el<HTMLElement>('ol', classes: ['list'], attrs: {'aria-label': 'Bookmarks'});
  final empty = el<HTMLElement>('p', classes: ['empty']);
  final cut = el<HTMLElement>('p', classes: ['cut']);
  final bar = el<HTMLElement>('div', classes: ['selection', 'bulk']);
  replaceChildren(root, [
    el('header', classes: ['list-head'], children: [title, count]),
    error,
    list,
    empty,
    cut,
    bar,
  ]);

  final countText = computed(() => describeCount(state.route.value, state.total.value));
  final cutText = computed(
    () => state.hasMore.value ? describeCut(state.route.value, state.items.value.length, state.total.value) : '',
  );
  final emptyText = computed(() => _emptyText(state));
  return (Disposer()
        ..add(effect(() => _renderTitle(title, state.route.value)))
        ..add(bindText(countText, count))
        ..add(bindText(cutText, cut))
        ..add(effect(() => setBoolAttr(cut, 'hidden', cutText.value.isEmpty)))
        ..add(bindText(state.loadError, error))
        ..add(effect(() => setBoolAttr(error, 'hidden', state.loadError.value == null)))
        ..add(bindText(emptyText, empty))
        ..add(effect(() => setBoolAttr(empty, 'hidden', emptyText.value.isEmpty)))
        ..add(bindClass(state.loading, root, 'loading'))
        ..add(
          effect(() {
            _renderRows(list, state.items.value, untracked(() => state.selected.value));
            _markChecked(list, untracked(() => state.checks.ids.value));
          }),
        )
        ..add(effect(() => _markChecked(list, state.checks.ids.value)))
        ..add(bindClass(state.checks.any, list, 'checking'))
        ..add(delegate(list, 'click', 'input.pick', (e, box) => _check(state, box, e as MouseEvent)))
        ..add(mountBulkBar(bar, state, onRetag: onRetag))
        ..add(effect(() => _markSelected(list, state.selected.value)))
        ..add(delegate(title, 'click', 'button.untag', (_, b) => state.dropTag(b.getAttribute('data-tag')!)))
        ..add(delegate(list, 'click', '.row', (_, row) => state.select(_idOf(row))))
        ..add(delegate(list, 'focusin', '.row', (_, row) => state.select(_idOf(row))))
        // `close` does not bubble: listen while it goes down to the dialog.
        ..add(on(document, 'close', (e) => _refocus(list, e.target), capture: true))
        ..add(delegate(list, 'click', 'button.tag', (_, tag) => state.pickTag(tag.getAttribute('data-tag')!)))
        ..add(delegate(list, 'click', 'button[data-action]', (_, button) => _act(state, button, onEdit))))
      .dispose;
}

/// Opens [b] in a new tab, without telling the site where it came from.
void openBookmark(Bookmark b) => window.open(b.url, '_blank', 'noopener,noreferrer');

String _emptyText(AppState state) {
  if (state.items.value.isNotEmpty || state.loadError.value != null) return '';
  if (state.loading.value) return 'Loading…';
  final route = state.route.value;
  if (route.text.trim().isNotEmpty || route.tags.isNotEmpty) return 'Nothing matches.';
  return _emptyView(route.view);
}

String _emptyView(View view) => switch (view) {
  View.all => 'No bookmarks yet. Import a browser’s with: dmarks import <file>',
  View.toRead => 'Nothing to read.',
  View.favorites => 'No favorites yet.',
  View.invalid => 'No dead links.',
  View.trash => 'The trash is empty.',
  View.tags || View.bookmarklet => '',
};

/// The view's name; with picked tags, the tags under the view's name, each
/// with a button that drops it (Escape drops the last one).
void _renderTitle(HTMLElement title, Route route) {
  final view = route.view == View.all ? 'All bookmarks' : route.view.label;
  if (route.tags.isEmpty) return replaceChildren(title, [el('h1', text: view)]);
  final last = route.tags.last;
  replaceChildren(title, [
    el('span', classes: ['crumb'], text: view),
    el(
      'h1',
      children: [
        for (final tag in route.tags) ...[
          if (tag != route.tags.first) el('span', classes: ['plus'], attrs: {'aria-hidden': 'true'}, text: '+'),
          el(
            'span',
            classes: ['picked'],
            children: [
              text(tag),
              _untag(tag, esc: tag == last),
            ],
          ),
        ],
      ],
    ),
  ]);
}

HTMLElement _untag(String tag, {required bool esc}) => el(
  'button',
  classes: ['untag'],
  attrs: {
    'type': 'button',
    'data-tag': tag,
    'title': esc ? 'Remove the tag (Esc)' : 'Remove the tag',
    'aria-label': esc ? 'Remove the tag $tag (Esc)' : 'Remove the tag $tag',
  },
  children: [Icon.close.build()],
);

void _renderRows(HTMLElement list, List<Bookmark> items, int selected) {
  final hadFocus = _holdsFocus(list);
  replaceChildren(list, [for (final b in items) bookmarkRow(b)]);
  _markSelected(list, selected, scroll: false);
  if (hadFocus) _focusSelected(list);
}

/// Marks row [selected] of [list] and makes it, with its links and
/// buttons, the list's only Tab stop. When focus is in the list, on
/// another row, it moves to [selected].
void _markSelected(HTMLElement list, int selected, {bool scroll = true}) {
  final rows = list.children;
  for (var i = 0; i < rows.length; i++) {
    final row = rows.item(i)!;
    final on = i == selected;
    toggleClass(row, 'selected', on);
    setAttr(row, 'aria-current', on ? 'true' : null);
    _setTabStop(row, on);
    if (on && scroll) row.scrollIntoView(ScrollIntoViewOptions(block: 'nearest'));
  }
  final row = _selectedRow(list);
  if (row != null && _holdsFocus(list) && !row.contains(document.activeElement)) focus(row, preventScroll: true);
}

void _setTabStop(Element row, bool on) {
  final index = on ? '0' : '-1';
  row.setAttribute('tabindex', index);
  final controls = row.querySelectorAll('a, button, input');
  for (var i = 0; i < controls.length; i++) {
    (controls.item(i)! as Element).setAttribute('tabindex', index);
  }
}

HTMLElement? _selectedRow(HTMLElement list) => list.querySelector('.row.selected') as HTMLElement?;

bool _holdsFocus(HTMLElement list) => list.contains(document.activeElement);

void _focusSelected(HTMLElement list) {
  if (_selectedRow(list) case final row?) focus(row, preventScroll: true);
}

/// After [dialog] closes, focus goes back where it was. If that row was
/// redrawn meanwhile, focus is left in the closed dialog (or nowhere), and
/// the selected row takes it.
void _refocus(HTMLElement list, EventTarget? dialog) {
  final active = document.activeElement;
  final lost = active == null || active == document.body || (dialog.isA<Node>() && (dialog! as Node).contains(active));
  if (lost && list.getClientRects().length > 0) _focusSelected(list);
}

BookmarkId _idOf(Element row) => BookmarkId(int.parse(row.getAttribute('data-id')!));

/// Ticks the box of each [checked] row.
void _markChecked(HTMLElement list, Set<BookmarkId> checked) {
  final rows = list.children;
  for (var i = 0; i < rows.length; i++) {
    final row = rows.item(i)!;
    final on = checked.contains(_idOf(row));
    toggleClass(row, 'checked', on);
    (row.querySelector('input.pick')! as HTMLInputElement).checked = on;
  }
}

/// A click on a row's box checks it or unchecks it; with Shift, it checks
/// the rows from the last one clicked.
void _check(AppState state, Element box, MouseEvent e) {
  final id = _idOf(box.closest('.row')!);
  if (e.shiftKey) {
    state.checks.extendTo(id);
  } else {
    state.checks.toggle(id);
  }
}

void _act(AppState state, Element button, void Function(Bookmark) onEdit) {
  final row = button.closest('.row');
  if (row == null) return;
  final id = _idOf(row);
  final b = state.items.peek().where((b) => b.id == id).firstOrNull;
  if (b == null) return;
  state.select(id);
  switch (button.getAttribute('data-action')) {
    case 'favorite':
      unawaited(state.toggleFavorite(b));
    case 'toread':
      unawaited(state.toggleToRead(b));
    case 'edit':
      onEdit(b);
    case 'delete':
      unawaited(state.delete(b));
    case 'restore':
      unawaited(state.restore(b));
  }
}

/// One row of the list.
HTMLElement bookmarkRow(Bookmark b) {
  final check = describeCheck(b);
  return el(
    'li',
    classes: ['row', if (b.isInvalid) 'invalid'],
    attrs: {'data-id': '${b.id.value}'},
    children: [
      el(
        'input',
        classes: ['pick'],
        attrs: {'type': 'checkbox', 'data-control': 'pick', 'aria-label': 'Check “${displayTitle(b)}”'},
      ),
      el(
        'div',
        classes: ['body'],
        children: [
          el(
            'div',
            classes: ['line'],
            children: [
              el('a', classes: ['title'], attrs: _link(b.url), text: displayTitle(b)),
              el('div', classes: ['actions'], children: b.isDeleted ? [_restoreButton()] : _buttons(b)),
              el('time', attrs: {'datetime': b.createdAt.toIso8601String()}, text: formatDate(b.createdAt)),
            ],
          ),
          el('div', classes: ['meta'], children: _meta(b)),
          if (b.description.trim().isNotEmpty)
            el('p', classes: ['desc'], attrs: {'title': b.description}, text: b.description),
          if (check != null) el('p', classes: ['check'], text: check),
          if (b.redirectUrl case final String to) _redirect(to),
        ],
      ),
    ],
  );
}

Map<String, String> _link(String url) => {'href': url, 'target': '_blank', 'rel': 'noopener noreferrer'};

List<Node> _meta(Bookmark b) => [
  el('span', classes: ['url'], attrs: {'title': displayUrl(b.url)}, text: displayHost(b.url)),
  for (final t in b.tags) el('button', classes: ['tag'], attrs: {'type': 'button', 'data-tag': t}, text: t),
];

HTMLElement _redirect(String to) => el(
  'p',
  classes: ['redirect'],
  attrs: {'title': 'Apply with: dmarks validate --apply-redirects'},
  children: [
    text('Moved permanently to '),
    el('a', attrs: _link(to), text: displayUrl(to)),
  ],
);

/// The row's buttons, trash first so it sits furthest from the favorite
/// and to-read marks by the date. They keep their places on hover: the
/// ones not shown take their room, so the pointer never lands on another.
List<Node> _buttons(Bookmark b) => [
  _button('delete', 'Move to trash (d)', Icon.trash),
  _button('edit', 'Edit (e)', Icon.pencil),
  _button('toread', b.toRead ? 'Mark as read (t)' : 'Read later (t)', Icon.clock, pressed: b.toRead),
  _button('favorite', b.favorite ? 'Unfavorite (f)' : 'Favorite (f)', Icon.star, pressed: b.favorite),
];

HTMLElement _restoreButton() => _button('restore', 'Restore (r)', Icon.restore);

HTMLElement _button(String action, String label, Icon icon, {bool? pressed}) => el(
  'button',
  classes: ['act', action],
  attrs: {
    'type': 'button',
    'data-action': action,
    'title': label,
    'aria-label': label,
    if (pressed != null) 'aria-pressed': '$pressed',
  },
  children: [icon.build()],
);
