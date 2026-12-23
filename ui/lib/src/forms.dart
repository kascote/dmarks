import 'package:domkit/domkit.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

/// A labelled form field: `<label class="field"><span>label</span>input</label>`.
HTMLElement formField(String label, HTMLElement input) => el(
  'label',
  classes: ['field'],
  children: [
    el('span', classes: ['label'], text: label),
    input,
  ],
);

/// Calls [run] on Cmd/Ctrl+Enter inside [target], preventing the default
/// action.
Dispose onModEnter(EventTarget target, void Function() run) => on(target, 'keydown', (event) {
  final e = event as KeyboardEvent;
  if (e.key == 'Enter' && (e.metaKey || e.ctrlKey)) {
    e.preventDefault();
    run();
  }
});
