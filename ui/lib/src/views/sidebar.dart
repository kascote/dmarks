import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import '../state/format.dart';
import '../state/route.dart';
import '../state/state.dart';

/// The sidebar in [root]: the list views with their counts; the tags of
/// the bookmarks listed, each with how many of them have it, most first,
/// narrowed by a filter box, the picked ones first and pressed; and links
/// to the tags page and the bookmarklet.
///
/// A view link switches view in place, the current one marked
/// `aria-current="page"`; the links stay real (`?view=…`) for a middle
/// click. A tag narrows the list further, to the bookmarks that also have
/// it; a picked one widens it again. Off a list (the tags page) every tag
/// shows, and one starts a list of its own.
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
  final source = computed(() => state.route.value.view.listsBookmarks ? state.shownTags.value : state.tags.value);
  final picked = computed(() => state.route.value.tags);
  final shown = computed(() => sidebarTags(source.value, picked.value, words.value));
  final scope = Disposer()
    ..add(delegate(root, 'click', 'a[data-view]', (event, link) => _switchView(state, event as MouseEvent, link)))
    ..add(effect(() => _renderTags(tags, shown.value, untracked(() => picked.value))))
    ..add(effect(() => _markTag(tags, picked.value)))
    ..add(effect(() => filter.placeholder = 'Filter ${formatCount(source.value.length)} tags'))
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

void _pick(AppState state, String? tag) {
  if (tag == null) return;
  final r = state.route.peek();
  if (r.view.listsBookmarks && r.tags.contains(tag)) {
    state.dropTag(tag);
  } else {
    state.pickTag(tag);
  }
}

/// Renders [shown] into [list], keeping focus on the tag that had it.
void _renderTags(HTMLElement list, List<Tag> shown, List<String> picked) {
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

void _markTag(HTMLElement list, List<String> picked) {
  final buttons = list.querySelectorAll('button[data-tag]');
  for (var i = 0; i < buttons.length; i++) {
    final b = buttons.item(i)! as Element;
    b.setAttribute('aria-pressed', '${picked.contains(b.getAttribute('data-tag'))}');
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
