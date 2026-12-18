@TestOn('browser')
library;

import 'package:domkit/domkit.dart';
import 'package:test/test.dart';
import 'package:web/web.dart';

late HTMLElement root;
late Shortcuts shortcuts;
late List<String> fired;

/// Dispatches a keydown on [target] and returns whether it was prevented.
bool press(
  EventTarget target,
  String key, {
  String code = '',
  bool ctrl = false,
  bool meta = false,
  bool alt = false,
  bool shift = false,
  bool repeat = false,
  bool altGraph = false,
  int keyCode = 0,
}) {
  final event = KeyboardEvent(
    'keydown',
    KeyboardEventInit(
      key: key,
      code: code,
      ctrlKey: ctrl,
      metaKey: meta,
      altKey: alt,
      shiftKey: shift,
      repeat: repeat,
      modifierAltGraph: altGraph,
      keyCode: keyCode,
      bubbles: true,
      cancelable: true,
    ),
  );
  target.dispatchEvent(event);
  return event.defaultPrevented;
}

void Function() record(String name) =>
    () => fired.add(name);

void main() {
  setUp(() {
    root = el('div');
    document.body!.appendChild(root);
    fired = [];
    shortcuts = Shortcuts(target: root, mac: false);
  });
  tearDown(() {
    shortcuts.dispose();
    root.remove();
  });

  test('mod means Ctrl off Apple platforms and Cmd on them', () {
    shortcuts.register('mod+enter', record('run'));
    expect(press(root, 'Enter', ctrl: true), isTrue);
    press(root, 'Enter', meta: true);
    expect(fired, ['run']);

    final mac = Shortcuts(target: root, mac: true);
    addTearDown(mac.dispose);
    mac.register('mod+enter', record('mac'));
    press(root, 'Enter', meta: true);
    expect(fired, ['run', 'mac']);
  });

  test('modifiers must match exactly', () {
    shortcuts
      ..register('f3', record('next'))
      ..register('shift+f3', record('prev'));
    press(root, 'F3');
    press(root, 'F3', shift: true);
    press(root, 'F3', ctrl: true);
    expect(fired, ['next', 'prev']);
  });

  test('chords are case-insensitive and support aliases', () {
    shortcuts
      ..register('Ctrl+Shift+K', record('k'))
      ..register('esc', record('esc'));
    press(root, 'K', ctrl: true, shift: true);
    press(root, 'Escape');
    expect(fired, ['k', 'esc']);
  });

  test('alt+letter matches the physical key when the character changes', () {
    shortcuts.register('alt+g', record('g'));
    press(root, '©', code: 'KeyG', alt: true); // Alt+G on a Mac
    press(root, 'g', code: 'KeyG', alt: true);
    press(root, '©', code: 'KeyH', alt: true);
    expect(fired, ['g', 'g']);
  });

  test('shift is ignored for punctuation unless named', () {
    shortcuts
      ..register('mod+/', record('help'))
      ..register('shift+?', record('list'));
    press(root, '/', ctrl: true);
    press(root, '/', ctrl: true, shift: true);
    press(root, '?');
    press(root, '?', shift: true);
    expect(fired, ['help', 'help', 'list']);
  });

  test('plain keys do not fire inside text fields', () {
    final input = el('input');
    final area = el('textarea');
    final editable = el('div', attrs: {'contenteditable': 'true'});
    final plain = el('div', attrs: {'tabindex': '0'});
    root
      ..appendChild(input)
      ..appendChild(area)
      ..appendChild(editable)
      ..appendChild(plain);
    shortcuts
      ..register('g', record('g'))
      ..register('shift+g', record('G'))
      ..register('enter', record('enter'));
    for (final field in [input, area, editable]) {
      expect(press(field, 'g'), isFalse);
      press(field, 'G', shift: true);
      press(field, 'Enter');
    }
    expect(fired, isEmpty);
    press(plain, 'g'); // focusable, but neither a field nor a control
    press(root, 'Enter');
    expect(fired, ['g', 'enter']);
  });

  test('mod+enter, alt+letter, F3 and Escape fire inside text fields', () {
    final area = el('textarea');
    root.appendChild(area);
    shortcuts
      ..register('mod+enter', record('run'))
      ..register('alt+i', record('flag'))
      ..register('f3', record('next'))
      ..register('escape', record('cancel'));
    press(area, 'Enter', ctrl: true);
    press(area, 'i', code: 'KeyI', alt: true);
    press(area, 'F3');
    press(area, 'Escape');
    expect(fired, ['run', 'flag', 'next', 'cancel']);
  });

  test('on buttons and links only Enter and Space are kept back', () {
    final controls = [
      el('button'),
      el('a', attrs: {'href': '#x'}),
      el('input', attrs: {'type': 'checkbox'}),
      el('summary'),
      el('div', attrs: {'role': 'button', 'tabindex': '0'}),
    ];
    // ignore: prefer_foreach (tear-offs of JS interop members are disallowed)
    for (final c in controls) {
      root.appendChild(c);
    }
    shortcuts
      ..register('enter', record('enter'))
      ..register('space', record('space'))
      ..register('mod+enter', record('run'));
    for (final c in controls) {
      expect(press(c, 'Enter'), isFalse);
      expect(press(c, ' '), isFalse);
    }
    expect(fired, isEmpty);
    shortcuts
      ..register('k', record('k'))
      ..register('/', record('/'))
      ..register('arrowdown', record('down'));
    for (final c in controls) {
      expect(press(c, 'k'), isTrue);
    }
    press(controls.first, '/');
    press(controls.first, 'ArrowDown');
    press(controls.first, 'Enter', ctrl: true);
    expect(fired, ['k', 'k', 'k', 'k', 'k', '/', 'down', 'run']);
    shortcuts.register('enter', record('opted'), inFields: true);
    press(controls.first, 'Enter');
    expect(fired.last, 'opted');
  });

  test('plain keys do not fire on widgets that read keys of their own', () {
    final widgets = [
      el('input', attrs: {'type': 'radio'}),
      el('input', attrs: {'type': 'range'}),
      el('select'),
      el('div', attrs: {'role': 'tab', 'tabindex': '0'}),
      el('div', attrs: {'role': 'option', 'tabindex': '0'}),
    ];
    // ignore: prefer_foreach (tear-offs of JS interop members are disallowed)
    for (final w in widgets) {
      root.appendChild(w);
    }
    shortcuts
      ..register('k', record('k'))
      ..register('arrowdown', record('down'))
      ..register('enter', record('enter'))
      ..register('mod+enter', record('run'))
      ..register('escape', record('esc'));
    for (final w in widgets) {
      expect(press(w, 'k'), isFalse);
      expect(press(w, 'ArrowDown'), isFalse);
      press(w, 'Enter');
    }
    expect(fired, isEmpty);
    press(widgets.first, 'Enter', ctrl: true);
    press(widgets.first, 'Escape');
    expect(fired, ['run', 'esc']);
  });

  test('a modal dialog takes the keys from registries outside it', () {
    final dialog = el<HTMLDialogElement>('dialog', children: [el('p', text: 'Sure?')]);
    root.appendChild(dialog);
    final inside = Shortcuts(target: dialog, mac: false);
    addTearDown(inside.dispose);
    shortcuts.register('k', record('page'));
    inside.register('k', record('dialog'));

    dialog.showModal();
    press(dialog, 'k');
    press(root, 'k');
    expect(fired, ['dialog'], reason: 'the page stands aside');

    dialog.close();
    press(root, 'k');
    expect(fired, ['dialog', 'page']);

    dialog.show(); // not modal: the page keeps its keys
    press(root, 'k');
    expect(fired, ['dialog', 'page', 'page']);
    dialog.close();
  });

  test('keydown events that are not KeyboardEvents are ignored', () {
    shortcuts.register('f3', record('next'));
    // A throwing listener does not throw from dispatchEvent; it is reported
    // as a window error event.
    final errors = <String>[];
    final stop = on(window, 'error', (e) {
      errors.add((e as ErrorEvent).message);
      e.preventDefault();
    });
    root.dispatchEvent(Event('keydown', EventInit(bubbles: true)));
    stop();
    expect(errors, isEmpty);
    press(root, 'F3');
    expect(fired, ['next']);
  });

  test('keyCode 229 (IME composition) is ignored', () {
    shortcuts.register('mod+enter', record('run'));
    expect(press(root, 'Enter', ctrl: true, keyCode: 229), isFalse);
    expect(fired, isEmpty);
  });

  test('auto-repeat is swallowed unless the registration opts in', () {
    shortcuts
      ..register('mod+enter', record('run'))
      ..register('f3', record('next'), repeat: true);
    press(root, 'Enter', ctrl: true);
    expect(press(root, 'Enter', ctrl: true, repeat: true), isTrue);
    press(root, 'F3');
    press(root, 'F3', repeat: true);
    expect(fired, ['run', 'next', 'next']);
  });

  test('AltGr does not trigger ctrl/alt chords', () {
    final area = el('textarea');
    root.appendChild(area);
    shortcuts
      ..register('ctrl+alt+q', record('q'))
      ..register('alt+q', record('alt'))
      ..register('f3', record('next'));
    // German layout: AltGr+Q types '@' and reports Ctrl+Alt on Windows.
    final prevented = press(area, '@', code: 'KeyQ', ctrl: true, alt: true, altGraph: true);
    expect(prevented, isFalse);
    press(area, '@', code: 'KeyQ', alt: true, altGraph: true);
    press(area, 'F3', altGraph: true);
    expect(fired, ['next']);
    press(area, 'q', code: 'KeyQ', ctrl: true, alt: true);
    expect(fired, ['next', 'q']);
  });

  test('inFields overrides the default either way', () {
    final input = el('input');
    root.appendChild(input);
    shortcuts
      ..register('enter', record('enter'), inFields: true)
      ..register('mod+s', record('save'), inFields: false);
    press(input, 'Enter');
    press(input, 's', ctrl: true);
    expect(fired, ['enter']);
  });

  test('inTextFields keeps a chord out of text fields only', () {
    final area = el('textarea');
    final text = el('input');
    final box = el('input', attrs: {'type': 'checkbox'});
    final button = el('button');
    final editable = el('div', attrs: {'contenteditable': 'true'});
    root.append(area);
    // ignore: prefer_foreach (tear-offs of JS interop members are disallowed)
    for (final e in [text, box, button, editable]) {
      root.appendChild(e);
    }
    shortcuts.register('alt+g', record('g'), inTextFields: false);
    // Option+G types "©" on a Mac: left to the text field.
    for (final field in [area, text, editable]) {
      expect(press(field, '©', code: 'KeyG', alt: true), isFalse);
    }
    expect(fired, isEmpty);
    expect(press(box, '©', code: 'KeyG', alt: true), isTrue);
    expect(press(button, '©', code: 'KeyG', alt: true), isTrue);
    expect(press(root, '©', code: 'KeyG', alt: true), isTrue);
    expect(fired, ['g', 'g', 'g']);
  });

  test('inTextFields can let a chord into text fields kept from controls', () {
    final input = el('input');
    final button = el('button');
    root
      ..appendChild(input)
      ..appendChild(button);
    shortcuts.register('k', record('k'), inFields: false, inTextFields: true);
    press(button, 'k');
    press(input, 'k');
    expect(fired, ['k']);
  });

  test('newest registration wins; disposing restores the previous one', () {
    shortcuts.register('escape', record('cancel'));
    final closeMenu = shortcuts.register('escape', record('close'));
    press(root, 'Escape');
    closeMenu();
    press(root, 'Escape');
    expect(fired, ['close', 'cancel']);
  });

  test('preventDefault can be turned off', () {
    shortcuts.register('f3', record('next'), preventDefault: false);
    expect(press(root, 'F3'), isFalse);
    expect(fired, ['next']);
  });

  test('already handled events are ignored', () {
    shortcuts.register('f3', record('next'));
    final input = el('input');
    root.appendChild(input);
    final stop = on(input, 'keydown', (e) => e.preventDefault());
    press(input, 'F3');
    stop();
    expect(fired, isEmpty);
  });

  test('dispose stops listening', () {
    shortcuts.register('f3', record('next'));
    shortcuts.dispose();
    expect(press(root, 'F3'), isFalse);
    expect(fired, isEmpty);
  });

  test('malformed chords are rejected', () {
    expect(() => shortcuts.register('mod+', record('x')), throwsArgumentError);
    expect(() => shortcuts.register('hyper+x', record('x')), throwsArgumentError);
  });
}
