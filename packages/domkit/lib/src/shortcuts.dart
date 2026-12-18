import 'dart:js_interop';

import 'package:observe/observe.dart';
import 'package:web/web.dart';

import 'events.dart';

/// A keyboard shortcut registry: one `keydown` listener, many chords.
///
/// Chords are written as modifiers and a key joined by `+`, case-insensitive:
/// `'mod+enter'`, `'shift+f3'`, `'alt+g'`, `'mod+/'`, `'escape'`.
///
/// - Modifiers: `mod` (Cmd on Apple platforms, Ctrl elsewhere), `ctrl`,
///   `meta` (alias `cmd`), `alt`, `shift`. Modifiers must match exactly:
///   `'f3'` does not fire for Shift+F3.
/// - Keys are `KeyboardEvent.key` names (`enter`, `escape` or `esc`, `f3`,
///   `arrowdown`, `space`, `plus`, `/`). Letters and digits also match by
///   physical key when a modifier turns them into another character (Alt+G
///   on a Mac types `©`).
/// - For a punctuation key, Shift is ignored unless the chord names it, since
///   many layouts need Shift to type the character at all.
///
/// Fields and controls: what the focused element does with keys decides
/// which chords fire on it. By default:
///
/// - In a text field (an input that takes typed text, a textarea,
///   contenteditable) and on a widget that reads keys of its own (`select`,
///   a radio button, a range, or an element with a `role` such as `tab`,
///   `option`, `menuitem` or `combobox`), only a chord with Ctrl, Cmd or
///   Alt, and the keys Escape and F1–F24, fire. Typing and arrow keys are
///   never hijacked.
/// - On a button or link (`button`, `a[href]`, `summary`, a checkbox, or
///   `role` `button`, `link`, `checkbox` or `switch`), everything fires but
///   plain Enter and Space, which still press it.
///
/// Pass `inFields` to override both, `inTextFields` for text fields alone.
///
/// Modal dialogs: while a `<dialog>` is open as modal (`showModal`), a
/// registry whose target is outside it stands aside, so keys reach only
/// what the dialog shows. Give a dialog its own registry on the dialog
/// element for keys of its own.
///
/// Ignored: events already handled (`defaultPrevented`), IME composition
/// (including `keyCode` 229), `keydown` events that are not keyboard events
/// (Chrome autofill sends those), Ctrl/Alt chords while AltGr is held (it
/// types characters such as `@` on German layouts), and auto-repeat unless
/// the registration passes `repeat: true`. When several registrations match,
/// the newest wins.
///
/// Alt chords on a Mac take over Option typing (Option+S types `ß`) when
/// they fire in fields; whether that is acceptable is the app's call, made
/// per registration with `inFields`, or with `inTextFields: false` to keep
/// a chord out of text fields only (it still fires on buttons and widgets).
///
/// ```dart
/// final shortcuts = Shortcuts();
/// scope
///   ..add(shortcuts.dispose)
///   ..add(shortcuts.register('mod+enter', run));
/// ```
class Shortcuts {
  /// Starts listening for `keydown` on [target] (default: the document).
  ///
  /// [mac] decides what `mod` means; by default it is detected from the
  /// browser. Call [dispose] to stop listening.
  new({EventTarget? target, bool? mac}) : _target = target ?? document, _mac = mac ?? _detectMac() {
    _stop = on(_target, 'keydown', (e) {
      if (e.isA<KeyboardEvent>()) _handle(e as KeyboardEvent);
    });
  }

  final EventTarget _target;
  final bool _mac;

  /// Whether `mod` means Cmd (Apple platforms) rather than Ctrl, for
  /// labelling shortcuts in the UI.
  bool get mac => _mac;

  late final Dispose _stop;
  final List<_Binding> _bindings = <_Binding>[];

  /// Calls [handler] when [chord] is pressed, and prevents the browser's
  /// default action for it unless [preventDefault] is false.
  ///
  /// [inFields] `true` lets the chord fire in text fields, on widgets and
  /// on buttons and links, `false` stops it on all of them, `null`
  /// (default) applies the rule described on [Shortcuts]. [inTextFields]
  /// decides for text fields alone (a textarea, contenteditable, or an
  /// input that takes typed text, not a checkbox or button input): `false`
  /// stops the chord there even where [inFields] lets it fire elsewhere;
  /// `null` (default) follows [inFields].
  ///
  /// Held-down keys repeat `keydown`; [handler] sees only the first press
  /// unless [repeat] is true (repeats are still swallowed when
  /// [preventDefault] is on).
  ///
  /// Throws an [ArgumentError] for a malformed chord. Returns a [Dispose]
  /// that removes the registration.
  Dispose register(
    String chord,
    void Function() handler, {
    bool? inFields,
    bool? inTextFields,
    bool preventDefault = true,
    bool repeat = false,
  }) {
    final binding = _Binding(
      _Chord.parse(chord, mac: _mac),
      handler,
      inFields: inFields,
      inTextFields: inTextFields,
      preventDefault: preventDefault,
      repeat: repeat,
    );
    _bindings.add(binding);
    return () => _bindings.remove(binding);
  }

  /// Stops listening and forgets every registration.
  void dispose() {
    _stop();
    _bindings.clear();
  }

  void _handle(KeyboardEvent event) {
    if (event.defaultPrevented || _composing(event) || _outsideOpenModal()) return;
    final focus = _focusOf(event.target);
    for (final binding in _bindings.reversed) {
      if (!binding.applies(event, focus)) continue;
      if (binding.preventDefault) event.preventDefault();
      if (!event.repeat || binding.repeat) binding.handler();
      return;
    }
  }

  /// Whether a modal dialog is open that does not hold this registry's
  /// target: the keys are the dialog's then.
  bool _outsideOpenModal() {
    final modal = document.querySelector('dialog:modal');
    return modal != null && !(_target.isA<Node>() && modal.contains(_target as Node));
  }

  static bool _composing(KeyboardEvent e) => e.isComposing || e.keyCode == 229;
}

class _Binding {
  new(
    this.chord,
    this.handler, {
    required bool? inFields,
    required bool? inTextFields,
    required this.preventDefault,
    required this.repeat,
  }) : _inWidgets = inFields ?? chord.firesInFieldsByDefault,
       _onPressables = inFields ?? (chord.firesInFieldsByDefault || !chord.pressesControls),
       _inTextFields = inTextFields ?? inFields ?? chord.firesInFieldsByDefault;

  final _Chord chord;
  final void Function() handler;
  final bool _inWidgets;
  final bool _onPressables;
  final bool _inTextFields;
  final bool preventDefault;
  final bool repeat;

  /// Whether this binding takes [event], given what has [focus].
  bool applies(KeyboardEvent event, _Focus focus) {
    final allowed = switch (focus) {
      _Focus.free => true,
      _Focus.textField => _inTextFields,
      _Focus.widget => _inWidgets,
      _Focus.pressable => _onPressables,
    };
    return allowed && chord.matches(event);
  }
}

/// What the focused element does with plain keys.
enum _Focus {
  /// Nothing: every chord may fire.
  free,

  /// Types them.
  textField,

  /// Reads them itself: arrows, type-ahead.
  widget,

  /// Is pressed with Enter or Space, and ignores the rest.
  pressable,
}

final RegExp _alnum = RegExp(r'^[a-z0-9]$');
final RegExp _functionKey = RegExp(r'^f([1-9]|1[0-9]|2[0-4])$');

const Map<String, String> _keyAliases = {'esc': 'escape', 'space': ' ', 'plus': '+', 'return': 'enter'};

class _Chord {
  new({required this.key, required this.ctrl, required this.meta, required this.alt, required this.shift});

  factory parse(String chord, {required bool mac}) {
    final parts = chord.toLowerCase().split('+');
    final key = parts.removeLast().trim();
    if (key.isEmpty) {
      throw ArgumentError.value(chord, 'chord', 'has no key');
    }
    final mods = {for (final raw in parts) _modifier(raw.trim(), chord, mac)};
    return _Chord(
      key: _keyAliases[key] ?? key,
      ctrl: mods.contains('ctrl'),
      meta: mods.contains('meta'),
      alt: mods.contains('alt'),
      shift: mods.contains('shift'),
    );
  }

  /// The canonical modifier for [name] in [chord].
  static String _modifier(String name, String chord, bool mac) => switch (name) {
    'mod' => mac ? 'meta' : 'ctrl',
    'cmd' || 'meta' => 'meta',
    'ctrl' || 'alt' || 'shift' => name,
    _ => throw ArgumentError.value(chord, 'chord', 'unknown modifier'),
  };

  final String key;
  final bool ctrl;
  final bool meta;
  final bool alt;
  final bool shift;

  bool get _isAlnum => _alnum.hasMatch(key);

  bool get _isPunctuation => key.length == 1 && !_isAlnum && key != ' ';

  bool get firesInFieldsByDefault => ctrl || meta || alt || key == 'escape' || _functionKey.hasMatch(key);

  /// Whether this is a key that presses a button or follows a link.
  bool get pressesControls => key == 'enter' || key == ' ';

  bool matches(KeyboardEvent e) => _modifiersMatch(e) && _keyMatches(e);

  bool _modifiersMatch(KeyboardEvent e) {
    // AltGr reports as Ctrl+Alt on Windows; it types, it is not a chord.
    if ((ctrl || alt) && e.getModifierState('AltGraph')) return false;
    final shiftOk = e.shiftKey == shift || (_isPunctuation && !shift);
    return shiftOk && e.ctrlKey == ctrl && e.metaKey == meta && e.altKey == alt;
  }

  bool _keyMatches(KeyboardEvent e) {
    final pressed = e.key.toLowerCase();
    if (pressed == key) return true;
    // A modifier may have changed the character; fall back to the
    // physical key for letters and digits.
    return _isAlnum && !_alnum.hasMatch(pressed) && e.code == _codeFor(key);
  }

  static String _codeFor(String alnum) => alnum.codeUnitAt(0) >= 0x61 ? 'Key${alnum.toUpperCase()}' : 'Digit$alnum';
}

/// What [target], the focused element, does with plain keys.
_Focus _focusOf(EventTarget? target) =>
    target != null && target.isA<HTMLElement>() ? _focusOfElement(target as HTMLElement) : _Focus.free;

_Focus _focusOfElement(HTMLElement element) {
  if (element.isContentEditable) return _Focus.textField;
  final tag = element.localName;
  if (tag == 'input') return _inputs[(element as HTMLInputElement).type] ?? _Focus.textField;
  if ((tag == 'a' || tag == 'area') && element.hasAttribute('href')) return _Focus.pressable;
  return _tags[tag] ?? _roles[element.getAttribute('role')] ?? _Focus.free;
}

const Map<String, _Focus> _tags = {
  'button': _Focus.pressable,
  'select': _Focus.widget,
  'summary': _Focus.pressable,
  'textarea': _Focus.textField,
};

/// Input types that take no typed text; every other type does.
const Map<String, _Focus> _inputs = {
  'button': _Focus.pressable,
  'checkbox': _Focus.pressable,
  'color': _Focus.pressable,
  'file': _Focus.pressable,
  'hidden': _Focus.free,
  'image': _Focus.pressable,
  'radio': _Focus.widget,
  'range': _Focus.widget,
  'reset': _Focus.pressable,
  'submit': _Focus.pressable,
};

const Map<String, _Focus> _roles = {
  'button': _Focus.pressable,
  'checkbox': _Focus.pressable,
  'link': _Focus.pressable,
  'switch': _Focus.pressable,
  'combobox': _Focus.widget,
  'menuitem': _Focus.widget,
  'menuitemcheckbox': _Focus.widget,
  'menuitemradio': _Focus.widget,
  'option': _Focus.widget,
  'radio': _Focus.widget,
  'searchbox': _Focus.widget,
  'slider': _Focus.widget,
  'spinbutton': _Focus.widget,
  'tab': _Focus.widget,
  'textbox': _Focus.widget,
  'treeitem': _Focus.widget,
};

bool _detectMac() {
  final nav = window.navigator;
  return nav.platform.toUpperCase().startsWith('MAC') || nav.userAgent.contains('Mac OS');
}
