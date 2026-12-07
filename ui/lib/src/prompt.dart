import 'dart:async';

import 'package:domkit/domkit.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

/// A modal `<dialog>` that asks one thing: a confirmation, or a line of
/// text. One instance serves every question; [dispose] removes it.
class Prompt {
  /// Builds the dialog inside [parent] (it starts closed).
  new(Element parent) {
    parent.appendChild(_dialog);
    _scope
      ..add(() => _dialog.remove())
      ..add(
        on(_form, 'submit', (e) {
          e.preventDefault();
          _finish(_asksText ? _input.value : '');
        }),
      )
      ..add(on(_cancel, 'click', (_) => _finish(null)))
      // Escape closes the dialog; a close queued by an earlier question
      // must not cancel a newer one.
      ..add(on(_dialog, 'close', (_) => _dialog.open ? null : _finish(null)));
  }

  late final HTMLDialogElement _dialog = el('dialog', classes: ['prompt'], children: [_form]);
  late final HTMLFormElement _form = el(
    'form',
    children: [
      _title,
      _message,
      _input,
      el('div', classes: ['buttons'], children: [_cancel, _ok]),
    ],
  );
  final HTMLElement _title = el('h2');
  final HTMLElement _message = el('p');
  final HTMLInputElement _input = el('input', attrs: {'type': 'text', 'autocomplete': 'off', 'spellcheck': 'false'});
  final HTMLButtonElement _cancel = el('button', attrs: {'type': 'button'}, text: 'Cancel');
  final HTMLButtonElement _ok = el('button', classes: ['primary'], attrs: {'type': 'submit'});
  final Disposer _scope = Disposer();
  Completer<String?>? _answer;
  bool _asksText = false;

  bool get isOpen => _dialog.open;

  /// Asks to confirm; completes with whether [ok] was chosen.
  Future<bool> confirm(String title, String message, {required String ok, bool danger = false}) async =>
      await _ask(title, message, ok: ok, danger: danger) != null;

  /// Asks for a line of text, starting from [initial]; completes with it,
  /// or `null` when cancelled.
  Future<String?> text(String title, String message, {required String initial, required String ok}) =>
      _ask(title, message, ok: ok, initial: initial);

  Future<String?> _ask(String title, String message, {required String ok, String? initial, bool danger = false}) {
    _finish(null);
    final answer = _answer = Completer<String?>();
    _title.textContent = title;
    _message.textContent = message;
    _ok.textContent = ok;
    toggleClass(_ok, 'danger', danger);
    _asksText = initial != null;
    setBoolAttr(_input, 'hidden', !_asksText);
    _input.value = initial ?? '';
    _dialog.showModal();
    if (initial == null) {
      focus(_ok);
    } else {
      _input
        ..focus()
        ..select();
    }
    return answer.future;
  }

  void _finish(String? value) {
    final answer = _answer;
    _answer = null;
    if (_dialog.open) _dialog.close();
    if (answer != null && !answer.isCompleted) answer.complete(value);
  }

  void dispose() {
    _finish(null);
    _scope.dispose();
  }
}
