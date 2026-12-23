import 'dart:async';

import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import '../dialogs/merge_dialog.dart';
import '../dialogs/prompt.dart';
import '../icons.dart';
import '../state/format.dart';
import '../state/state.dart';
import 'alike_view.dart';

/// The columns the tag table sorts by.
enum _By { name, count, last }

typedef _Sort = ({_By by, bool down});

/// Renders every tag into [root] as a table, narrowed by the search text:
/// its bookmarks, the tags most often with it and when it was last used,
/// sorted by any of those (by name to begin with, so look-alikes sit
/// together). A tag's name shows its bookmarks; its buttons rename it
/// (onto an existing name, the two merge) or delete it, after asking
/// through [prompt]. Checked tags can be merged, through [merge], or
/// deleted together. Above the table, tags that look alike can be merged
/// in a click ([mountAlike], which keeps what is not alike in [storage]).
Dispose mountTags(Element root, AppState state, Prompt prompt, MergeDialog merge, {Storage? storage}) {
  final sort = Signal<_Sort>((by: _By.name, down: false));
  final picked = Signal<Set<String>>(const {});
  final summary = el<HTMLElement>('p', classes: ['count']);
  final bar = el<HTMLElement>('div', classes: ['selection'], attrs: {'aria-label': 'Checked tags'});
  final all = el<HTMLInputElement>('input', attrs: {'type': 'checkbox', 'aria-label': 'Check every tag shown'});
  final head = _head(all);
  final body = el<HTMLElement>('tbody');
  final empty = el<HTMLElement>('p', classes: ['empty']);
  final alike = el<HTMLElement>('section', classes: ['alike'], attrs: {'aria-label': 'Tags that look alike'});
  replaceChildren(root, [
    el(
      'header',
      classes: ['list-head'],
      children: [
        el('h1', text: 'Tags'),
        summary,
      ],
    ),
    alike,
    el('table', classes: ['tag-table'], attrs: {'aria-label': 'Tags'}, children: [head, body]),
    empty,
    bar,
  ]);

  final matching = computed(() => matchingTags(state.tags.value, state.route.value.text));
  final shown = computed(() => _sorted(matching.value, sort.value));
  final chosen = computed(
    () => [
      for (final t in state.tags.value)
        if (picked.value.contains(t.name)) t,
    ],
  );
  Dispose act(String selector, void Function(String name) run) =>
      delegate(body, 'click', selector, (_, b) => run(_name(b)));
  return (Disposer()
        ..add(
          mountAlike(
            alike,
            tags: state.tags,
            filter: computed(() => state.route.value.text),
            onMerge: state.mergeTags,
            storage: storage,
          ),
        )
        ..add(bindText(computed(() => describeTags(state.tags.value.length, state.stats.value)), summary))
        ..add(effect(() => _renderRows(body, shown.value, untracked(() => picked.value))))
        ..add(effect(() => _markPicked(body, all, picked.value)))
        ..add(effect(() => _markSort(head, sort.value)))
        ..add(effect(() => _renderBar(bar, chosen.value)))
        ..add(bindText(computed(() => _emptyText(state, shown.value)), empty))
        ..add(effect(() => setBoolAttr(empty, 'hidden', shown.value.isNotEmpty)))
        ..add(delegate(head, 'click', 'button[data-sort]', (_, b) => sort.value = _next(sort.peek(), b)))
        ..add(on(all, 'change', (_) => picked.value = _checkAll(picked.peek(), shown.peek(), all.checked)))
        ..add(delegate(body, 'change', 'input.pick', (_, box) => picked.value = _check(picked.peek(), box)))
        ..add(delegate(bar, 'click', 'button.clear', (_, _) => picked.value = const {}))
        ..add(delegate(bar, 'click', 'button.merge', (_, _) => unawaited(_merge(state, merge, chosen.peek(), picked))))
        ..add(
          delegate(
            bar,
            'click',
            'button.delete',
            (_, _) => unawaited(_deleteAll(state, prompt, chosen.peek(), picked)),
          ),
        )
        ..add(act('button.tag-name', state.pickTag))
        ..add(act('button.rename', (name) => unawaited(_rename(state, prompt, name))))
        ..add(act('button.delete', (name) => unawaited(_delete(state, prompt, name)))))
      .dispose;
}

String _name(Element inRow) => inRow.closest('tr')!.getAttribute('data-tag')!;

String _emptyText(AppState state, List<Tag> shown) =>
    shown.isNotEmpty ? '' : (state.tags.value.isEmpty ? 'No tags yet.' : 'No tag matches.');

HTMLElement _head(HTMLInputElement all) {
  HTMLElement sortable(_By by, String label) => el(
    'th',
    attrs: {'scope': 'col', 'data-by': by.name},
    children: [
      el(
        'button',
        attrs: {'type': 'button', 'data-sort': by.name},
        children: [
          text(label),
          el('span', classes: ['arrow'], attrs: {'aria-hidden': 'true'}),
        ],
      ),
    ],
  );
  return el(
    'thead',
    children: [
      el(
        'tr',
        children: [
          el('th', classes: ['pick'], attrs: {'scope': 'col'}, children: [all]),
          sortable(_By.name, 'Tag'),
          sortable(_By.count, 'Bookmarks'),
          el('th', attrs: {'scope': 'col'}, text: 'Often with'),
          sortable(_By.last, 'Last used'),
          el(
            'th',
            attrs: {'scope': 'col'},
            children: [
              el('span', classes: ['sr-only'], text: 'Actions'),
            ],
          ),
        ],
      ),
    ],
  );
}

/// A click on column [b]: the same column again flips the order; another
/// starts in its natural one (names A to Z, the rest most first).
_Sort _next(_Sort now, Element b) {
  final by = _By.values.byName(b.getAttribute('data-sort')!);
  return by == now.by ? (by: by, down: !now.down) : (by: by, down: by != _By.name);
}

void _markSort(HTMLElement head, _Sort sort) {
  for (final by in _By.values) {
    final th = head.querySelector('th[data-by="${by.name}"]')!;
    final on = by == sort.by;
    setAttr(th, 'aria-sort', on ? (sort.down ? 'descending' : 'ascending') : null);
    th.querySelector('.arrow')!.textContent = on ? (sort.down ? '↓' : '↑') : '';
  }
}

List<Tag> _sorted(List<Tag> tags, _Sort sort) {
  int key(Tag a, Tag b) => switch (sort.by) {
    _By.name => a.name.compareTo(b.name),
    _By.count => a.count.compareTo(b.count),
    _By.last => (a.lastUsed?.millisecondsSinceEpoch ?? 0).compareTo(b.lastUsed?.millisecondsSinceEpoch ?? 0),
  };
  return [...tags]..sort((a, b) {
    final c = sort.down ? key(b, a) : key(a, b);
    return c != 0 ? c : a.name.compareTo(b.name);
  });
}

/// Renders [shown] into [body], keeping focus on the control that had it.
void _renderRows(HTMLElement body, List<Tag> shown, Set<String> picked) {
  final active = document.activeElement;
  final row = active != null && body.contains(active) ? active.closest('tr')?.getAttribute('data-tag') : null;
  final control = active?.getAttribute('data-control');
  final most = shown.fold(1, (n, t) => t.count > n ? t.count : n);
  replaceChildren(body, [for (final t in shown) _row(t, most)]);
  _markPicked(body, null, picked);
  if (row != null && control != null) {
    final again = _rowOf(body, row)?.querySelector('[data-control="$control"]');
    if (again case final HTMLElement e) focus(e);
  }
}

Element? _rowOf(HTMLElement body, String name) => body.querySelector('tr[data-tag="${escapeAttr(name)}"]');

HTMLElement _row(Tag t, int most) {
  final bar = el<HTMLElement>('span', classes: ['bar']);
  bar.style.width = '${(t.count / most * 100).clamp(2, 100).toStringAsFixed(1)}%';
  return el(
    'tr',
    attrs: {'data-tag': t.name},
    children: [
      el(
        'td',
        classes: ['pick'],
        children: [
          el(
            'input',
            classes: ['pick'],
            attrs: {'type': 'checkbox', 'aria-label': 'Check ${t.name}', 'data-control': 'pick'},
          ),
        ],
      ),
      el(
        'td',
        children: [
          el(
            'button',
            classes: ['tag-name'],
            attrs: {'type': 'button', 'title': 'Show its bookmarks', 'data-control': 'name'},
            text: t.name,
          ),
        ],
      ),
      el(
        'td',
        classes: ['n'],
        children: [
          el('span', text: formatCount(t.count)),
          el('span', classes: ['meter'], children: [bar]),
        ],
      ),
      el('td', classes: ['often'], text: t.oftenWith.join(', ')),
      el('td', classes: ['last'], children: [if (t.lastUsed case final at?) _time(at)]),
      el(
        'td',
        classes: ['actions'],
        children: [_button('rename', 'Rename', Icon.pencil, t.name), _button('delete', 'Delete', Icon.trash, t.name)],
      ),
    ],
  );
}

HTMLElement _time(DateTime at) => el('time', attrs: {'datetime': at.toIso8601String()}, text: formatDate(at));

HTMLElement _button(String action, String label, Icon icon, String name) => el(
  'button',
  classes: ['act', action],
  attrs: {'type': 'button', 'title': '$label tag', 'aria-label': '$label $name', 'data-control': action},
  children: [icon.build()],
);

/// Checks the boxes of [picked] tags in [body], and sets [all] to whether
/// every tag shown is checked (or some).
void _markPicked(HTMLElement body, HTMLInputElement? all, Set<String> picked) {
  final rows = body.querySelectorAll('tr[data-tag]');
  var checked = 0;
  for (var i = 0; i < rows.length; i++) {
    final row = rows.item(i)! as Element;
    final on = picked.contains(row.getAttribute('data-tag'));
    if (on) checked++;
    (row.querySelector('input.pick')! as HTMLInputElement).checked = on;
    toggleClass(row, 'picked', on);
  }
  if (all == null) return;
  all
    ..checked = rows.length > 0 && checked == rows.length
    ..indeterminate = checked > 0 && checked < rows.length;
}

Set<String> _check(Set<String> picked, Element box) {
  final name = _name(box);
  if ((box as HTMLInputElement).checked) return {...picked, name};
  return {...picked}..remove(name);
}

Set<String> _checkAll(Set<String> picked, List<Tag> shown, bool on) {
  final names = shown.map((t) => t.name);
  return on ? {...picked, ...names} : picked.difference(names.toSet());
}

/// The bar kept at the foot of the window while tags are checked: how
/// many, which, and what to do with them.
void _renderBar(HTMLElement bar, List<Tag> chosen) {
  setBoolAttr(bar, 'hidden', chosen.isEmpty);
  if (chosen.isEmpty) return replaceChildren(bar, const []);
  final merge = el<HTMLButtonElement>('button', classes: ['merge'], attrs: {'type': 'button'}, text: 'Merge…');
  if (chosen.length < 2) {
    merge
      ..disabled = true
      ..title = 'Check two tags or more to merge them';
  }
  replaceChildren(bar, [
    el('strong', text: '${chosen.length} tag${chosen.length == 1 ? '' : 's'} checked'),
    el('span', classes: ['names'], text: chosen.map((t) => t.name).join(', ')),
    merge,
    el('button', classes: ['delete'], attrs: {'type': 'button'}, text: 'Delete'),
    el('button', classes: ['clear'], attrs: {'type': 'button'}, text: 'Clear'),
  ]);
}

Future<void> _merge(AppState state, MergeDialog merge, List<Tag> chosen, Signal<Set<String>> picked) async {
  if (chosen.length < 2) return;
  final into = await merge.ask(chosen);
  if (into == null) return;
  if (await state.mergeTags([for (final t in chosen) t.name], into)) picked.value = const {};
}

Future<void> _deleteAll(AppState state, Prompt prompt, List<Tag> chosen, Signal<Set<String>> picked) async {
  if (chosen.isEmpty) return;
  final names = chosen.map((t) => '“${t.name}”').join(', ');
  final yes = await prompt.confirm(
    chosen.length == 1 ? 'Delete tag' : 'Delete ${chosen.length} tags',
    'Remove $names from every bookmark? The bookmarks stay.',
    ok: chosen.length == 1 ? 'Delete tag' : 'Delete tags',
    danger: true,
  );
  if (yes && await state.deleteTags([for (final t in chosen) t.name])) picked.value = const {};
}

Future<void> _rename(AppState state, Prompt prompt, String name) async {
  final to = await prompt.text(
    'Rename tag',
    'Every bookmark tagged “$name” gets the new name. An existing name merges the two tags.',
    initial: name,
    ok: 'Rename',
  );
  if (to == null || to.trim().isEmpty || to.trim() == name) return;
  await state.renameTag(name, to);
}

Future<void> _delete(AppState state, Prompt prompt, String name) async {
  final yes = await prompt.confirm(
    'Delete tag',
    'Remove “$name” from every bookmark? The bookmarks stay.',
    ok: 'Delete tag',
    danger: true,
  );
  if (yes) await state.deleteTag(name);
}
