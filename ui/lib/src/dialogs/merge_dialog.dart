import 'dart:async';

import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:web/web.dart';

import '../state/format.dart';
import 'dialog.dart';

/// A modal `<dialog>` that asks which name a merge of tags keeps: one of
/// theirs (the most used one first, and chosen) or a new one, and says
/// what will happen. One instance serves every merge; [dispose] removes it.
class MergeDialog {
  /// Builds the dialog inside [parent] (it starts closed).
  new(Element parent) {
    _modal = ModalDialog(parent, _dialog);
    _modal.scope
      ..add(on(_form, 'submit', _submit))
      ..add(on(_form, 'change', (_) => _update()))
      ..add(on(_name, 'input', (_) => _update()))
      ..add(on(_name, 'focus', (_) => _choose(_newRadio)))
      ..add(on(_cancel, 'click', (_) => _modal.finish(null)));
  }

  late final ModalDialog<String> _modal;

  late final HTMLDialogElement _dialog = el(
    'dialog',
    classes: ['merge'],
    attrs: {'aria-labelledby': 'merge-title'},
    children: [_form],
  );
  late final HTMLFormElement _form = el(
    'form',
    children: [
      _title,
      el('p', text: 'Which name stays?'),
      el(
        'fieldset',
        classes: ['choices'],
        attrs: {'aria-label': 'The name that stays'},
        children: [_choices, _newChoice],
      ),
      _summary,
      _error,
      el('div', classes: ['buttons'], children: [_cancel, _ok]),
    ],
  );
  final HTMLElement _title = el('h2', id: 'merge-title');
  final HTMLElement _choices = el('div');
  final HTMLInputElement _newRadio = el('input', attrs: {'type': 'radio', 'name': 'keep', 'value': ''});
  final HTMLInputElement _name = el(
    'input',
    attrs: {
      'type': 'text',
      'aria-label': 'A new name',
      'placeholder': 'A new name',
      'autocomplete': 'off',
      'spellcheck': 'false',
    },
  );
  late final HTMLElement _newChoice = el('label', classes: ['choice', 'new'], children: [_newRadio, _name]);
  final HTMLElement _summary = el('p', classes: ['summary']);
  final HTMLElement _error = el('p', classes: ['form-error'], attrs: {'role': 'alert'});
  final HTMLButtonElement _cancel = el('button', attrs: {'type': 'button'}, text: 'Cancel');
  final HTMLButtonElement _ok = el('button', classes: ['primary'], attrs: {'type': 'submit'});
  List<Tag> _tags = const [];

  bool get isOpen => _modal.isOpen;

  /// Asks which name [tags] (two or more) merge into; completes with it,
  /// normalized, or `null` when cancelled.
  Future<String?> ask(List<Tag> tags) => _modal.open(() {
    _tags = [...tags]..sort((a, b) => b.count.compareTo(a.count));
    _title.textContent = 'Merge ${tags.length} tags';
    replaceChildren(_choices, [for (final t in _tags) _choice(t)]);
    _name.value = '';
    _error.textContent = '';
    _choose(_choices.querySelector('input')! as HTMLInputElement);
  }, afterShow: () => focus(_ok));

  HTMLElement _choice(Tag t) => el(
    'label',
    classes: ['choice'],
    children: [
      el('input', attrs: {'type': 'radio', 'name': 'keep', 'value': t.name}),
      el('span', classes: ['name'], text: t.name),
      el('span', classes: ['n'], text: formatCount(t.count)),
    ],
  );

  void _choose(HTMLInputElement radio) {
    radio.checked = true;
    _update();
  }

  /// The name chosen as typed: a tag's, or the new one (maybe empty).
  String _kept() => _newRadio.checked ? _name.value.trim() : _checked()?.value ?? '';

  HTMLInputElement? _checked() => _form.querySelector('input[name="keep"]:checked') as HTMLInputElement?;

  void _update() {
    final keep = _tolerant(_kept());
    _error.textContent = '';
    _ok
      ..textContent = keep.isEmpty ? 'Merge' : 'Merge into $keep'
      ..disabled = keep.isEmpty;
    _summary.textContent = keep.isEmpty ? '' : describeMerge([for (final t in _tags) t.name], keep);
  }

  /// [name] normalized, or as it is while it is not a valid tag yet.
  static String _tolerant(String name) {
    try {
      return normalizeTag(name);
    } on InvalidTag {
      return name;
    }
  }

  void _submit(Event e) {
    e.preventDefault();
    try {
      final keep = normalizeTag(_kept());
      _modal.finish(keep);
    } on InvalidTag catch (error) {
      _error.textContent = error.message;
    }
  }

  void dispose() => _modal.dispose();
}
