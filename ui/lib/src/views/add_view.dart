import 'dart:async';

import 'package:domkit/domkit.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import '../state/add.dart';
import '../tag_field.dart';

/// The `/add` page in [root]: a form prefilled from [request], or from the
/// bookmark the URL already has. Enter saves (from any field but the
/// description, where Cmd/Ctrl+Enter does) and then [close] runs; Escape
/// runs [close] without saving. [close] defaults to closing the window,
/// which works when the bookmarklet opened it; otherwise the page says it
/// is done.
///
/// Focus starts on the tags, or on Save for a read-later request, so one
/// Enter saves it.
Dispose mountAdd(Element root, AddState state, AddRequest request, {void Function()? close}) {
  final view = _AddView(state, close ?? () => window.close());
  replaceChildren(root, [view.element]);
  unawaited(view.start(request));
  return view.dispose;
}

class _AddView {
  new(this._state, this._close) {
    _scope
      ..add(_tags.dispose)
      ..add(bindText(_state.heading, _heading))
      ..add(effect(() => document.title = '${_state.heading.value} — dmarks'))
      ..add(bindText(_state.note, _note))
      ..add(effect(() => setBoolAttr(_note, 'hidden', _state.note.value.isEmpty)))
      ..add(bindText(_state.error, _errorLine))
      ..add(effect(() => setBoolAttr(_errorLine, 'hidden', _state.error.value == null)))
      ..add(effect(() => _showPhase(_state.phase.value)))
      ..add(bindText(computed(() => _state.existing.value?.isDeleted ?? false ? 'Restore and save' : 'Save'), _save))
      ..add(
        on(_form, 'submit', (e) {
          e.preventDefault();
          unawaited(_submit());
        }),
      )
      ..add(on(element, 'keydown', _key))
      ..add(on(_cancel, 'click', (_) => _close()));
  }

  final AddState _state;
  final void Function() _close;
  final Disposer _scope = Disposer();
  late final TagField _tags = TagField(known: _state.tags.peek, onError: (m) => _state.error.value = m);

  late final HTMLElement element = el('div', children: [_heading, _note, _form, _done]);
  final HTMLElement _heading = el('h1');
  final HTMLElement _note = el('p', classes: ['note']);
  late final HTMLFormElement _form = el(
    'form',
    attrs: {'novalidate': ''},
    children: [
      _field('URL', _url),
      _field('Title', _title),
      _field('Description', _description),
      _tags.element,
      el('div', classes: ['flags'], children: [_check('To read', _toRead), _check('Favorite', _favorite)]),
      _errorLine,
      el('div', classes: ['buttons'], children: [_cancel, _save]),
    ],
  );
  final HTMLInputElement _url = el('input', attrs: {'type': 'url', 'name': 'url', 'spellcheck': 'false'});
  final HTMLInputElement _title = el('input', attrs: {'type': 'text', 'name': 'title'});
  final HTMLTextAreaElement _description = el('textarea', attrs: {'name': 'description', 'rows': '3'});
  final HTMLInputElement _toRead = el('input', attrs: {'type': 'checkbox', 'name': 'toRead'});
  final HTMLInputElement _favorite = el('input', attrs: {'type': 'checkbox', 'name': 'favorite'});
  final HTMLElement _errorLine = el('p', classes: ['form-error'], attrs: {'role': 'alert'});
  final HTMLButtonElement _cancel = el('button', attrs: {'type': 'button'}, text: 'Cancel');
  final HTMLButtonElement _save = el('button', classes: ['primary'], attrs: {'type': 'submit'});
  final HTMLElement _done = el(
    'p',
    classes: ['done'],
    attrs: {'role': 'status'},
    children: [
      text('Saved. You can close this window, or '),
      el('a', attrs: {'href': '/'}, text: 'open dmarks'),
      text('.'),
    ],
  );

  Future<void> start(AddRequest request) async {
    _fill(request.form);
    _fill(await _state.start(request));
    if (_url.value.isEmpty) {
      _url.focus();
    } else if (request.later) {
      _save.focus();
    } else {
      _tags.input.focus();
    }
  }

  void dispose() => _scope.dispose();

  Future<void> _submit() async {
    if (!_tags.commit()) return;
    final refill = await _state.save(_values());
    if (refill != null) {
      _fill(refill);
      _tags.input.focus();
    } else if (_state.phase.peek() == AddPhase.saved) {
      _close();
    }
  }

  AddForm _values() => (
    url: _url.value.trim(),
    title: _title.value.trim(),
    description: _description.value.trim(),
    tags: _tags.tags.peek(),
    toRead: _toRead.checked,
    favorite: _favorite.checked,
  );

  void _fill(AddForm form) {
    _url.value = form.url;
    _title.value = form.title;
    _description.value = form.description;
    _tags.reset(form.tags);
    _toRead.checked = form.toRead;
    _favorite.checked = form.favorite;
  }

  void _showPhase(AddPhase phase) {
    final saved = phase == AddPhase.saved;
    setBoolAttr(_form, 'hidden', saved);
    setBoolAttr(_done, 'hidden', !saved);
    setBoolAttr(_save, 'disabled', phase != AddPhase.ready);
    toggleClass(element, 'busy', phase == AddPhase.loading || phase == AddPhase.saving);
  }

  /// Escape cancels; Cmd/Ctrl+Enter saves from any field, the description
  /// too.
  void _key(Event event) {
    final e = event as KeyboardEvent;
    if (e.key == 'Escape') {
      e.preventDefault();
      _close();
    } else if (e.key == 'Enter' && (e.metaKey || e.ctrlKey)) {
      e.preventDefault();
      _form.requestSubmit();
    }
  }

  static HTMLElement _field(String label, HTMLElement input) => el(
    'label',
    classes: ['field'],
    children: [
      el('span', classes: ['label'], text: label),
      input,
    ],
  );

  static HTMLElement _check(String label, HTMLInputElement box) =>
      el('label', classes: ['check-field'], children: [box, text(' $label')]);
}
