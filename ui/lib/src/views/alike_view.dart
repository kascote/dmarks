import 'dart:async';
import 'dart:convert';

import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import '../state/format.dart';

/// Where the groups found not to be the same are kept, in this browser.
const notAlikeKey = 'dmarks.notAlike';

/// How many groups show before "Show more".
const _first = 5;

/// Renders into [root] the tags that look alike ([lookAlikeTags]), narrowed
/// by [filter]: each group's tags with their counts, why they look alike, a
/// button that merges them via [onMerge] into the most used one (or the one
/// clicked), and one that says they are not the same, remembered in
/// [storage] (default: this browser's local storage). [root] is hidden
/// while there is nothing to show.
Dispose mountAlike(
  HTMLElement root, {
  required ReadonlySignal<List<Tag>> tags,
  required ReadonlySignal<String> filter,
  required Future<bool> Function(List<String> names, String into) onMerge,
  Storage? storage,
}) {
  final store = storage ?? window.localStorage;
  final dismissed = Signal<Set<String>>(_load(store));
  final more = Signal(false);
  final keep = <String, String>{};
  final count = el<HTMLElement>('span', classes: ['n']);
  final list = el<HTMLElement>('ul', classes: ['alike-groups']);
  final rest = el<HTMLButtonElement>('button', classes: ['more'], attrs: {'type': 'button'});
  replaceChildren(root, [
    el(
      'div',
      classes: ['alike-head'],
      children: [
        el('h2', text: 'Tags that look alike'),
        count,
      ],
    ),
    el('p', classes: ['hint'], text: 'A merge keeps the most used name; click another to keep that one.'),
    list,
    rest,
  ]);

  final groups = computed(() {
    final allTags = tags.value;
    final shown = {for (final t in matchingTags(allTags, filter.value)) t.name};
    return [
      for (final g in lookAlikeTags(allTags))
        if (!dismissed.value.contains(g.key) && g.tags.any((t) => shown.contains(t.name))) g,
    ];
  });

  void render() {
    final all = groups.value;
    final open = more.value || all.length <= _first;
    setBoolAttr(root, 'hidden', all.isEmpty);
    count.textContent = all.length == 1 ? '1 group' : '${all.length} groups';
    replaceChildren(list, [for (final g in open ? all : all.take(_first)) _group(g, keep[g.key] ?? g.keep)]);
    setBoolAttr(rest, 'hidden', open);
    rest.textContent = all.length - _first == 1 ? 'Show 1 more group' : 'Show ${all.length - _first} more groups';
  }

  void choose(Element tag) {
    final item = tag.closest('li')!;
    final name = tag.getAttribute('data-tag')!;
    keep[item.getAttribute('data-key')!] = name;
    _markKept(item, name);
  }

  void dismiss(Element item) {
    final next = {...dismissed.peek(), item.getAttribute('data-key')!};
    store.setItem(notAlikeKey, jsonEncode(next.toList()..sort()));
    dismissed.value = next;
  }

  return (Disposer()
        ..add(effect(render))
        ..add(on(rest, 'click', (_) => more.value = true))
        ..add(delegate(list, 'click', 'button.alike-tag', (_, b) => choose(b)))
        ..add(delegate(list, 'click', 'button.dismiss', (_, b) => dismiss(b.closest('li')!)))
        ..add(delegate(list, 'click', 'button.merge', (_, b) => unawaited(_merge(onMerge, b.closest('li')!)))))
      .dispose;
}

Set<String> _load(Storage store) {
  try {
    final saved = jsonDecode(store.getItem(notAlikeKey) ?? '[]');
    return {if (saved is List) ...saved.whereType<String>()};
  } on FormatException {
    return {};
  }
}

HTMLElement _group(LookAlike g, String kept) {
  final item = el<HTMLElement>(
    'li',
    attrs: {'data-key': g.key},
    children: [
      el(
        'div',
        classes: ['names'],
        attrs: {'role': 'group', 'aria-label': 'The name kept'},
        children: [
          for (final t in g.tags)
            el(
              'button',
              classes: ['alike-tag'],
              attrs: {'type': 'button', 'data-tag': t.name},
              children: [
                text(t.name),
                el('span', classes: ['n'], text: formatCount(t.count)),
              ],
            ),
        ],
      ),
      el('span', classes: ['why'], text: g.reason.label),
      el('button', classes: ['merge'], attrs: {'type': 'button'}),
      el('button', classes: ['dismiss'], attrs: {'type': 'button'}, text: 'Not the same'),
    ],
  );
  _markKept(item, kept);
  return item;
}

void _markKept(Element item, String kept) {
  final tags = item.querySelectorAll('button.alike-tag');
  final names = <String>[];
  for (var i = 0; i < tags.length; i++) {
    final b = tags.item(i)! as Element;
    final name = b.getAttribute('data-tag')!;
    names.add(name);
    setAttr(b, 'aria-pressed', '${name == kept}');
  }
  final merge = item.querySelector('button.merge')! as HTMLElement..textContent = 'Merge into $kept';
  setAttr(merge, 'data-keep', kept);
  setAttr(merge, 'title', describeMerge(names, kept));
}

Future<void> _merge(Future<bool> Function(List<String> names, String into) onMerge, Element item) async {
  final into = item.querySelector('button.merge')!.getAttribute('data-keep')!;
  final tags = item.querySelectorAll('button.alike-tag');
  await onMerge([for (var i = 0; i < tags.length; i++) (tags.item(i)! as Element).getAttribute('data-tag')!], into);
}
