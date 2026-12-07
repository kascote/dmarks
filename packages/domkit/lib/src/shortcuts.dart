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
/// Fields and controls: by default a chord with Ctrl, Cmd or Alt, and the
/// keys Escape and F1–F24, fire while focus is in a text field (input,
/// textarea, select, contenteditable) or on an activatable control (button,
/// link, checkbox, radio, `summary`, or an element with a widget `role` such
/// as `button`, `tab` or `option`); anything else (a plain letter,
/// Shift+letter, Enter, Space) does not, so typing is never hijacked and
/// Enter/Space still activate the focused control. Pass `inFields` to
/// override.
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
/// a chord out of text fields only (it still fires on buttons and tabs).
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
  new({EventTarget? target, bool? mac}) : _mac = mac ?? _detectMac() {
    _stop = on(target ?? document, 'keydown', (e) {
      if (e.isA<KeyboardEvent>()) _handle(e as KeyboardEvent);
    });
  }

  final bool _mac;

  /// Whether `mod` means Cmd (Apple platforms) rather than Ctrl, for
  /// labelling shortcuts in the UI.
  bool get mac => _mac;

  late final Dispose _stop;
  final List<_Binding> _bindings = <_Binding>[];

  /// Calls [handler] when [chord] is pressed, and prevents the browser's
  /// default action for it unless [preventDefault] is false.
  ///
  /// [inFields] `true` lets the chord fire inside text fields and on
  /// controls, `false` stops it there, `null` (default) applies the rule
  /// described on [Shortcuts]. [inTextFields] decides for text fields
  /// alone (a textarea, contenteditable, or an input that takes typed
  /// text, not a checkbox or button input): `false` stops the chord there
  /// even where [inFields] lets it fire on controls; `null` (default)
  /// follows [inFields].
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
    if (event.defaultPrevented || _composing(event)) return;
    final target = event.target;
    final inField = _isFieldOrControl(target);
    final inTextField = inField && _isTextField(target);
    for (final binding in _bindings.reversed) {
      final applies = binding.applies(event, inField: inField, inTextField: inTextField);
      if (!applies) continue;
      if (binding.preventDefault) event.preventDefault();
      if (!event.repeat || binding.repeat) binding.handler();
      return;
    }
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
  }) : allowedInFields = inFields ?? chord.firesInFieldsByDefault,
       allowedInTextFields = inTextFields ?? inFields ?? chord.firesInFieldsByDefault;

  final _Chord chord;
  final void Function() handler;
  final bool allowedInFields;
  final bool allowedInTextFields;
  final bool preventDefault;
  final bool repeat;

  /// Whether this binding takes [event], given where focus is.
  bool applies(KeyboardEvent event, {required bool inField, required bool inTextField}) {
    final allowed = inTextField ? allowedInTextFields : allowedInFields;
    return (allowed || !inField) && chord.matches(event);
  }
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

/// Whether plain keys on [target] belong to it: a text field types them, an
/// activatable control uses Enter/Space.
bool _isFieldOrControl(EventTarget? target) {
  if (target == null || !target.isA<HTMLElement>()) return false;
  final element = target as HTMLElement;
  if (element.isContentEditable) return true;
  final tag = element.localName;
  if (_fieldTags.contains(tag)) return true;
  if (tag == 'a' || tag == 'area') return element.hasAttribute('href');
  return _controlRoles.contains(element.getAttribute('role'));
}

/// Whether [target] (a field or control) takes typed text: a textarea,
/// contenteditable, or an input other than the button-like and picker
/// types.
bool _isTextField(EventTarget? target) {
  final element = target! as HTMLElement;
  if (element.isContentEditable) return true;
  return switch (element.localName) {
    'textarea' => true,
    'input' => !_nonTextInputs.contains((element as HTMLInputElement).type),
    _ => false,
  };
}

const Set<String> _nonTextInputs = {
  'button',
  'checkbox',
  'color',
  'file',
  'hidden',
  'image',
  'radio',
  'range',
  'reset',
  'submit',
};

const Set<String> _fieldTags = {'button', 'input', 'select', 'summary', 'textarea'};

const Set<String> _controlRoles = {
  'button',
  'checkbox',
  'link',
  'menuitem',
  'menuitemcheckbox',
  'menuitemradio',
  'option',
  'radio',
  'switch',
  'tab',
  'textbox',
  'combobox',
  'searchbox',
};

bool _detectMac() {
  final nav = window.navigator;
  return nav.platform.toUpperCase().startsWith('MAC') || nav.userAgent.contains('Mac OS');
}
