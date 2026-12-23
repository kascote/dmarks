import 'dart:async';

import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import '../state/api.dart';
import '../state/edit.dart';
import '../state/state.dart';
import '../tag_field.dart';

/// The bookmark editor: a modal `<dialog>` for the URL, title, description
/// and tags, saved explicitly. Only changed fields are sent. A failed save
/// (such as a URL another bookmark has) keeps the dialog open and says why.
///
/// Tags work as in [TagField]. Cmd/Ctrl+Enter saves from any field.
class Editor {
  /// Builds the dialog inside [parent] (it starts closed).
  new(Element parent, this._state) {
    parent.appendChild(_dialog);
    _scope
      ..add(() => _dialog.remove())
      ..add(_tags.dispose)
      ..add(bindText(_error, _errorLine))
      ..add(effect(() => setBoolAttr(_errorLine, 'hidden', _error.value == null)))
      ..add(bindClass(_saving, _dialog, 'saving'))
      ..add(effect(() => setBoolAttr(_save, 'disabled', _saving.value)))
      ..add(
        on(_form, 'submit', (e) {
          e.preventDefault();
          unawaited(_submit());
        }),
      )
      ..add(on(_form, 'keydown', _formKey))
      ..add(on(_cancel, 'click', (_) => close()))
      ..add(on(_dialog, 'close', (_) => _bookmark = null));
  }

  final AppState _state;
  final Disposer _scope = Disposer();
  late final TagField _tags = TagField(known: _state.tags.peek, onError: (m) => _error.value = m);
  final Signal<String?> _error = Signal(null);
  final Signal<bool> _saving = Signal(false);
  Bookmark? _bookmark;

  late final HTMLDialogElement _dialog = el('dialog', classes: ['editor'], children: [_form]);
  late final HTMLFormElement _form = el(
    'form',
    attrs: {'novalidate': ''},
    children: [
      el('h2', text: 'Edit bookmark'),
      _field('URL', _url),
      _field('Title', _title),
      _field('Description', _description),
      _tags.element,
      _errorLine,
      el('div', classes: ['buttons'], children: [_cancel, _save]),
    ],
  );
  final HTMLInputElement _url = el('input', attrs: {'type': 'url', 'name': 'url', 'spellcheck': 'false'});
  final HTMLInputElement _title = el('input', attrs: {'type': 'text', 'name': 'title'});
  final HTMLTextAreaElement _description = el('textarea', attrs: {'name': 'description', 'rows': '3'});
  final HTMLElement _errorLine = el('p', classes: ['form-error'], attrs: {'role': 'alert'});
  final HTMLButtonElement _cancel = el('button', attrs: {'type': 'button'}, text: 'Cancel');
  final HTMLButtonElement _save = el('button', classes: ['primary'], attrs: {'type': 'submit'}, text: 'Save');

  bool get isOpen => _dialog.open;

  void open(Bookmark b) {
    _bookmark = b;
    _url.value = b.url;
    _title.value = b.title;
    _description.value = b.description;
    _tags.reset(b.tags);
    batch(() {
      _error.value = null;
      _saving.value = false;
    });
    _dialog.showModal();
    _title.focus();
  }

  void close() {
    if (_dialog.open) _dialog.close();
    _bookmark = null;
  }

  void dispose() {
    close();
    _scope.dispose();
  }

  Future<void> _submit() async {
    final b = _bookmark;
    if (b == null || _saving.peek()) return;
    if (!_tags.commit()) return;
    final Edit edit;
    try {
      edit = Edit.between(
        b,
        url: _url.value,
        title: _title.value,
        description: _description.value,
        tags: _tags.tags.peek(),
      );
    } on DmarksException catch (e) {
      _error.value = e.message;
      return;
    }
    if (edit.isEmpty) return close();
    _saving.value = true;
    try {
      await _state.save(b, edit);
      close();
    } on ApiException catch (e) {
      _error.value = e.message;
    } finally {
      _saving.value = false;
    }
  }

  void _formKey(Event event) {
    final e = event as KeyboardEvent;
    if (e.key == 'Enter' && (e.metaKey || e.ctrlKey)) {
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
}
