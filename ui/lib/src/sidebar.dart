import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import 'format.dart';
import 'route.dart';
import 'state.dart';

/// The sidebar in [root]: the list views with their counts; the tags with
/// theirs, most used first, narrowed by a filter box, the picked one
/// pressed; and links to the tags page and the bookmarklet.
///
/// A view link switches view in place, the current one marked
/// `aria-current="page"`; the links stay real (`?view=…`) for a middle
/// click. A tag narrows the list to it, or widens it again when it was the
/// picked one.
Dispose mountSidebar(Element root, AppState state) {
  final links = {for (final v in View.values) v: _viewLink(v)};
  final filter = el<HTMLInputElement>(
    'input',
    classes: ['tag-filter'],
    attrs: {'type': 'search', 'aria-label': 'Filter tags', 'autocomplete': 'off', 'spellcheck': 'false'},
  );
  final tags = el<HTMLElement>('ul', classes: ['side-tags'], attrs: {'aria-label': 'Tags'});
  replaceChildren(root, [
    el(
      'nav',
      classes: ['views'],
      attrs: {'aria-label': 'Views'},
      children: [
        for (final v in View.values)
          if (v.listsBookmarks) links[v]!,
      ],
    ),
    el(
      'section',
      classes: ['tag-box'],
      attrs: {'aria-labelledby': 'side-tags-title'},
      children: [
        el(
          'div',
          classes: ['head'],
          children: [
            el('h2', id: 'side-tags-title', text: 'Tags'),
            links[View.tags]!,
          ],
        ),
        filter,
        tags,
      ],
    ),
    links[View.bookmarklet]!,
  ]);

  final words = Signal('');
  final shown = computed(() => matchingTags(state.tags.value, words.value));
  final scope = Disposer()
    ..add(delegate(root, 'click', 'a[data-view]', (event, link) => _switchView(state, event as MouseEvent, link)))
    ..add(effect(() => _renderTags(tags, shown.value, untracked(() => state.route.value.tag))))
    ..add(effect(() => _markTag(tags, state.route.value.tag)))
    ..add(effect(() => filter.placeholder = 'Filter ${formatCount(state.tags.value.length)} tags'))
    ..add(on(filter, 'input', (_) => words.value = filter.value))
    ..add(on(filter, 'keydown', (e) => _filterKey(e as KeyboardEvent, filter, words)))
    ..add(delegate(tags, 'click', 'button[data-tag]', (_, b) => _pick(state, b.getAttribute('data-tag'))));
  for (final MapEntry(key: view, value: link) in links.entries) {
    scope.add(effect(() => setAttr(link, 'aria-current', state.route.value.view == view ? 'page' : null)));
    if (link.querySelector('.n') case final n?) scope.add(bindText(computed(() => _count(view, state.stats.value)), n));
  }
  return scope.dispose;
}

HTMLAnchorElement _viewLink(View v) {
  final search = Route(view: v).toSearch();
  return el(
    'a',
    attrs: {'href': search.isEmpty ? '/' : search, 'data-view': v.param},
    children: [
      el('span', classes: ['label'], text: v == View.tags ? 'Manage' : v.label),
      if (v.listsBookmarks) el('span', classes: ['n']),
    ],
  );
}

void _switchView(AppState state, MouseEvent e, Element link) {
  if (e.button != 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
  e.preventDefault();
  state.go(state.route.peek().copyWith(view: View.parse(link.getAttribute('data-view'))));
}

String _count(View view, Stats? stats) {
  final n = stats == null ? null : view.count(stats);
  return n == null || n == 0 ? '' : formatCount(n);
}

void _pick(AppState state, String? tag) => state.filterByTag(state.route.peek().tag == tag ? null : tag);

/// Renders [shown] into [list], keeping focus on the tag that had it.
void _renderTags(HTMLElement list, List<Tag> shown, String? picked) {
  final active = document.activeElement;
  final focused = active != null && list.contains(active) ? active.getAttribute('data-tag') : null;
  replaceChildren(list, [
    for (final t in shown)
      el(
        'li',
        children: [
          el(
            'button',
            attrs: {'type': 'button', 'data-tag': t.name, 'aria-pressed': 'false'},
            children: [
              el('span', classes: ['name'], text: t.name),
              el('span', classes: ['n'], text: formatCount(t.count)),
            ],
          ),
        ],
      ),
    if (shown.isEmpty) el('li', classes: ['none'], text: 'No tag matches.'),
  ]);
  _markTag(list, picked);
  if (focused != null) {
    if (list.querySelector('button[data-tag="${_escapeCss(focused)}"]') case final HTMLElement b) focus(b);
  }
}

void _markTag(HTMLElement list, String? picked) {
  final buttons = list.querySelectorAll('button[data-tag]');
  for (var i = 0; i < buttons.length; i++) {
    final b = buttons.item(i)! as Element;
    b.setAttribute('aria-pressed', '${b.getAttribute('data-tag') == picked}');
  }
}

/// Escape empties the filter box before it does anything else.
void _filterKey(KeyboardEvent e, HTMLInputElement filter, Signal<String> words) {
  if (e.key != 'Escape' || filter.value.isEmpty) return;
  e.preventDefault();
  filter.value = '';
  words.value = '';
}

String _escapeCss(String s) => s.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
