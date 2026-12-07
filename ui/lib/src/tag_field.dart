import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import 'icons.dart';

/// A form field for a bookmark's tags: one chip per tag, each with a remove
/// button, and an input that offers every known tag as autocomplete.
///
/// Enter or a comma adds what is typed; Backspace in the empty input removes
/// the last tag. Enter in the empty input is left alone, so it submits the
/// form.
class TagField {
  /// `known` gives every tag with its count, for autocomplete; `onError`
  /// is told why a name is not a valid tag (and `null` once it is fixed).
  new({required this._known, required this._onError}) {
    _scope
      ..add(bindList(tags, _chips, (t, _) => _chip(t)))
      ..add(on(input, 'keydown', _key))
      ..add(on(input, 'input', (_) => commit(onlyBeforeComma: true)))
      ..add(delegate(_chips, 'click', 'button', (_, b) => _remove(b.getAttribute('data-tag')!)));
  }

  final List<Tag> Function() _known;
  final void Function(String?) _onError;
  final Disposer _scope = Disposer();

  /// The tags in the field, in the order they were added.
  final Signal<List<String>> tags = Signal(const []);

  static int _ids = 0;
  final String _listId = 'tag-options-${_ids++}';

  late final HTMLInputElement input = el(
    'input',
    attrs: {
      'type': 'text',
      'list': _listId,
      'placeholder': 'Add a tag',
      'aria-label': 'Add a tag',
      'autocomplete': 'off',
      'spellcheck': 'false',
    },
  );
  final HTMLElement _chips = el('span', classes: ['chips']);
  late final HTMLDataListElement _options = el('datalist', id: _listId);

  /// The labelled field, ready to go in a form.
  late final HTMLElement element = el(
    'div',
    classes: ['field'],
    children: [
      el('span', classes: ['label'], text: 'Tags'),
      el('div', classes: ['tag-editor'], children: [_chips, input]),
      _options,
    ],
  );

  /// Starts over with [names] and an empty input.
  void reset(List<String> names) {
    input.value = '';
    tags.value = names;
    _fillOptions();
  }

  /// Adds what the input holds (each comma-separated part) as tags. With
  /// [onlyBeforeComma], only once a comma has been typed, keeping what
  /// follows it. Returns false, after reporting why, when a name is not a
  /// valid tag; a form calls this before saving.
  bool commit({bool onlyBeforeComma = false}) {
    final typed = input.value;
    if (onlyBeforeComma && !typed.contains(',')) return true;
    final parts = typed.split(',');
    final rest = onlyBeforeComma ? parts.removeLast() : '';
    try {
      final names = normalizeTags(parts.where((p) => p.trim().isNotEmpty));
      tags.value = {...tags.peek(), ...names}.toList();
      _onError(null);
      input.value = rest;
      _fillOptions();
      return true;
    } on InvalidTag catch (e) {
      _onError(e.message);
      return false;
    }
  }

  void dispose() => _scope.dispose();

  void _key(Event event) {
    final e = event as KeyboardEvent;
    if (e.key == 'Enter' && !e.metaKey && !e.ctrlKey && input.value.trim().isNotEmpty) {
      e.preventDefault();
      commit();
    } else if (e.key == 'Backspace' && input.value.isEmpty && tags.peek().isNotEmpty) {
      tags.value = [...tags.peek()]..removeLast();
      _fillOptions();
    }
  }

  void _remove(String name) {
    tags.value = [...tags.peek()]..remove(name);
    _fillOptions();
    input.focus();
  }

  /// Every known tag the field does not have yet, most used first.
  void _fillOptions() {
    final have = tags.peek().toSet();
    final options = [..._known().where((t) => !have.contains(t.name))]..sort((a, b) => b.count.compareTo(a.count));
    replaceChildren(_options, [
      for (final t in options) el('option', attrs: {'value': t.name}),
    ]);
  }

  static HTMLElement _chip(String name) => el(
    'span',
    classes: ['chip'],
    children: [
      text(name),
      el(
        'button',
        attrs: {'type': 'button', 'data-tag': name, 'aria-label': 'Remove tag $name', 'title': 'Remove'},
        children: [Icon.close.build()],
      ),
    ],
  );
}
