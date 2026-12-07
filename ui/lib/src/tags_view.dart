import 'dart:async';

import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import 'format.dart';
import 'icons.dart';
import 'prompt.dart';
import 'state.dart';

/// Renders every tag into [root], narrowed by the search text, most used
/// first. A tag's name shows its bookmarks; its buttons rename it (onto an
/// existing name, the two merge) or delete it from every bookmark, after
/// asking through [prompt].
Dispose mountTags(Element root, AppState state, Prompt prompt) {
  final count = el<HTMLElement>('span', classes: ['count']);
  final list = el<HTMLElement>('ul', classes: ['tag-list'], attrs: {'aria-label': 'Tags'});
  final empty = el<HTMLElement>('p', classes: ['empty']);
  replaceChildren(root, [
    el(
      'div',
      classes: ['bar'],
      children: [
        el('span', classes: ['filter']),
        count,
      ],
    ),
    list,
    empty,
  ]);

  final shown = computed(() => matchingTags(state.tags.value, state.route.value.text));
  return (Disposer()
        ..add(bindList(shown, list, (t, _) => _row(t)))
        ..add(
          bindText(
            shown,
            count,
            (tags) => tags.isEmpty ? '' : '${formatCount(tags.length)} tag${tags.length == 1 ? '' : 's'}',
          ),
        )
        ..add(bindText(shown, empty, (tags) => tags.isEmpty ? 'No tags.' : ''))
        ..add(effect(() => setBoolAttr(empty, 'hidden', shown.value.isNotEmpty)))
        ..add(delegate(list, 'click', 'button.tag', (_, b) => state.filterByTag(_name(b))))
        ..add(delegate(list, 'click', 'button.rename', (_, b) => unawaited(_rename(state, prompt, _name(b)))))
        ..add(delegate(list, 'click', 'button.delete', (_, b) => unawaited(_delete(state, prompt, _name(b))))))
      .dispose;
}

String _name(Element button) => button.closest('li')!.getAttribute('data-tag')!;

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

HTMLElement _row(Tag t) => el(
  'li',
  attrs: {'data-tag': t.name},
  children: [
    el('button', classes: ['tag'], attrs: {'type': 'button', 'title': 'Show its bookmarks'}, text: t.name),
    el('span', classes: ['n'], text: formatCount(t.count)),
    el(
      'span',
      classes: ['actions'],
      children: [_button('rename', 'Rename', Icon.pencil), _button('delete', 'Delete', Icon.trash)],
    ),
  ],
);

HTMLElement _button(String cls, String label, Icon icon) => el(
  'button',
  classes: ['act', cls],
  attrs: {'type': 'button', 'title': '$label tag', 'aria-label': '$label tag'},
  children: [icon.build()],
);
