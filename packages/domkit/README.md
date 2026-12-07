# domkit

Small DOM toolkit over `package:web` and `dart:js_interop`: typed queries,
element builders, disposable event listeners and delegation,
class/attribute/ARIA/focus helpers, bindings from `observe` signals to the
DOM, and a keyboard shortcut registry. Every listener and binding returns a
`Dispose` callback for a `Disposer` to own.

```dart
import 'package:domkit/domkit.dart';
import 'package:observe/observe.dart';

final count = Signal(0);
final items = Signal(<String>[]);
final list = $<HTMLElement>('#list');                      // throws if missing
final shortcuts = Shortcuts();
final scope = Disposer()
  ..add(shortcuts.dispose)
  ..add(bindText(count, $<HTMLElement>('#label')))
  ..add(on($<HTMLButtonElement>('button#inc'), 'click', (_) => count.value++))
  ..add(bindList(items, list, (item, _) => el('li', classes: ['row'], text: item)))
  ..add(delegate(list, 'click', '.row', (e, row) => print(row.textContent)))
  ..add(shortcuts.register('mod+enter', () => count.value++)); // Ctrl or Cmd
```

Notes:

- Type arguments of `$`, `$$` and `el` are static casts: `package:web` types
  are erased at run time, so they cannot be checked generically. Put the tag
  in the selector (`'button#inc'`) when it matters. A missing element throws
  a `StateError` naming the selector.
- Shortcuts: `mod` is Cmd on Apple platforms and Ctrl elsewhere; modifiers
  match exactly. In text fields, chords with Ctrl/Cmd/Alt, Escape and
  F-keys fire, plain keys do not (override per registration with
  `inFields`). On buttons, links, checkboxes and other controls plain keys
  are left alone too, so Enter/Space still activate them. The newest
  registration for a chord wins.
- Ignored by the registry: auto-repeat (opt in with `repeat: true`), IME
  composition, non-keyboard `keydown` events (autofill), and Ctrl/Alt chords
  typed with AltGr.
- Mac Option typing: an Alt chord that fires in a field takes over the
  character Option would type (Option+S is `ß`). domkit does not decide
  this; the app chooses per registration: `inFields: false` keeps a chord
  out of every field and control, `inTextFields: false` keeps it out of
  text-entry fields only (it still fires on buttons, tabs and other
  controls).
- `bindList` re-renders every child on each change; no diffing.

Deliberately does not: render templates, diff a virtual DOM, manage
components, or know anything about regx.

- Platform: browser only (depends on `web`, `observe`).
- Tests: `dart test -p chrome`

Origin: copied from regx (local repository, no remote) at commit `5be105b`,
`packages/domkit`. dmarks is its home from then on; it was brought
up to `very_good_analysis` on arrival.
