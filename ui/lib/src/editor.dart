import 'dart:async';

import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import 'api.dart';
import 'edit.dart';
import 'icons.dart';
import 'state.dart';

/// The bookmark editor: a modal `<dialog>` for the URL, title, description
/// and tags, saved explicitly. Only changed fields are sent. A failed save
/// (such as a URL another bookmark has) keeps the dialog open and says why.
///
/// Tags: Enter or a comma adds what is typed (with autocomplete from every
/// known tag), Backspace in the empty field removes the last one.
/// Cmd/Ctrl+Enter saves from any field.
class Editor {
  /// Builds the dialog inside [parent] (it starts closed).
  new(Element parent, this._state) {
    parent.appendChild(_dialog);
    _scope
      ..add(() => _dialog.remove())
      ..add(bindList(_tags, _chips, (t, _) => _chip(t)))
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
      ..add(on(_tagInput, 'keydown', _tagKey))
      ..add(on(_tagInput, 'input', (_) => _addTyped(onlyBeforeComma: true)))
      ..add(delegate(_chips, 'click', 'button', (_, b) => _removeTag(b.getAttribute('data-tag')!)))
      ..add(on(_cancel, 'click', (_) => close()))
      ..add(on(_dialog, 'close', (_) => _bookmark = null));
  }

  final AppState _state;
  final Disposer _scope = Disposer();
  final Signal<List<String>> _tags = Signal(const []);
  final Signal<String?> _error = Signal(null);
  final Signal<bool> _saving = Signal(false);
  Bookmark? _bookmark;

  static int _ids = 0;
  final String _listId = 'tag-options-${_ids++}';

  late final HTMLDialogElement _dialog = el('dialog', classes: ['editor'], children: [_form]);
  late final HTMLFormElement _form = el(
    'form',
    attrs: {'novalidate': ''},
    children: [
      el('h2', text: 'Edit bookmark'),
      _field('URL', _url),
      _field('Title', _title),
      _field('Description', _description),
      el(
        'div',
        classes: ['field'],
        children: [
          el('span', classes: ['label'], text: 'Tags'),
          el('div', classes: ['tag-editor'], children: [_chips, _tagInput]),
        ],
      ),
      _options,
      _errorLine,
      el('div', classes: ['buttons'], children: [_cancel, _save]),
    ],
  );
  final HTMLInputElement _url = el('input', attrs: {'type': 'url', 'name': 'url', 'spellcheck': 'false'});
  final HTMLInputElement _title = el('input', attrs: {'type': 'text', 'name': 'title'});
  final HTMLTextAreaElement _description = el('textarea', attrs: {'name': 'description', 'rows': '3'});
  final HTMLElement _chips = el('span', classes: ['chips']);
  late final HTMLInputElement _tagInput = el(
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
  late final HTMLDataListElement _options = el('datalist', id: _listId);
  final HTMLElement _errorLine = el('p', classes: ['form-error'], attrs: {'role': 'alert'});
  final HTMLButtonElement _cancel = el('button', attrs: {'type': 'button'}, text: 'Cancel');
  final HTMLButtonElement _save = el('button', classes: ['primary'], attrs: {'type': 'submit'}, text: 'Save');

  bool get isOpen => _dialog.open;

  void open(Bookmark b) {
    _bookmark = b;
    _url.value = b.url;
    _title.value = b.title;
    _description.value = b.description;
    _tagInput.value = '';
    batch(() {
      _tags.value = b.tags;
      _error.value = null;
      _saving.value = false;
    });
    _fillOptions();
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
    if (!_addTyped()) return;
    final Edit edit;
    try {
      edit = Edit.between(b, url: _url.value, title: _title.value, description: _description.value, tags: _tags.peek());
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

  void _tagKey(Event event) {
    final e = event as KeyboardEvent;
    if (e.key == 'Enter' && !e.metaKey && !e.ctrlKey && _tagInput.value.trim().isNotEmpty) {
      e.preventDefault();
      _addTyped();
    } else if (e.key == 'Backspace' && _tagInput.value.isEmpty && _tags.peek().isNotEmpty) {
      _tags.value = [..._tags.peek()]..removeLast();
    }
  }

  /// Adds what the tag field holds (each comma-separated part) as tags.
  /// With [onlyBeforeComma], only once a comma has been typed. Returns
  /// false, after saying why, when a name is not a valid tag.
  bool _addTyped({bool onlyBeforeComma = false}) {
    final typed = _tagInput.value;
    if (onlyBeforeComma && !typed.contains(',')) return true;
    final parts = typed.split(',');
    final rest = onlyBeforeComma ? parts.removeLast() : '';
    try {
      final names = normalizeTags(parts.where((p) => p.trim().isNotEmpty));
      batch(() {
        _tags.value = {..._tags.peek(), ...names}.toList();
        _error.value = null;
      });
      _tagInput.value = rest;
      _fillOptions();
      return true;
    } on InvalidTag catch (e) {
      _error.value = e.message;
      return false;
    }
  }

  void _removeTag(String name) {
    _tags.value = [..._tags.peek()]..remove(name);
    _fillOptions();
    _tagInput.focus();
  }

  /// Every known tag the bookmark does not have yet, most used first.
  void _fillOptions() {
    final have = _tags.peek().toSet();
    final tags = [..._state.tags.peek().where((t) => !have.contains(t.name))]
      ..sort((a, b) => b.count.compareTo(a.count));
    replaceChildren(_options, [
      for (final t in tags) el('option', attrs: {'value': t.name}),
    ]);
  }

  static HTMLElement _field(String label, HTMLElement input) => el(
    'label',
    classes: ['field'],
    children: [
      el('span', classes: ['label'], text: label),
      input,
    ],
  );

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
