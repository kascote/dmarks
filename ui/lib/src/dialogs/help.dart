import 'package:domkit/domkit.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import '../keys.dart';

/// The keyboard shortcuts, in a modal `<dialog>` over the page. `?` or
/// Escape closes it, as does its Close button.
class KeyHelp {
  /// Builds the dialog inside [parent] (it starts closed).
  new(Element parent) {
    parent.appendChild(_dialog);
    _keys.register('?', close);
    _scope
      ..add(() => _dialog.remove())
      ..add(_keys.dispose)
      ..add(on(_close, 'click', (_) => close()));
  }

  final Disposer _scope = Disposer();
  late final Shortcuts _keys = Shortcuts(target: _dialog);
  final HTMLButtonElement _close = el('button', classes: ['close'], attrs: {'type': 'button'}, text: 'Close');
  late final HTMLDialogElement _dialog = el(
    'dialog',
    classes: ['help'],
    attrs: {'aria-labelledby': 'help-title'},
    children: [
      el(
        'div',
        classes: ['head'],
        children: [
          el('h2', id: 'help-title', text: 'Keyboard shortcuts'),
          _close,
        ],
      ),
      el('div', classes: ['groups'], children: [for (final (title, keys) in keyGroups) _group(title, keys)]),
    ],
  );

  bool get isOpen => _dialog.open;

  void open() {
    if (!_dialog.open) _dialog.showModal();
  }

  void close() {
    if (_dialog.open) _dialog.close();
  }

  void dispose() {
    close();
    _scope.dispose();
  }

  static HTMLElement _group(String title, List<(String, String)> keys) => el(
    'section',
    children: [
      el('h3', text: title),
      el(
        'dl',
        children: [
          for (final (chord, what) in keys) ...[
            el('dt', children: [for (final k in chord.split(' ')) el('kbd', text: k)]),
            el('dd', text: what),
          ],
        ],
      ),
    ],
  );
}
