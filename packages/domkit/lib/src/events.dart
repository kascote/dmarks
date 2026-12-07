import 'dart:js_interop';

import 'package:observe/observe.dart';
import 'package:web/web.dart';

/// Adds a listener for [type] events on [target] and returns a [Dispose]
/// that removes it.
///
/// The handler gets a plain [Event]; cast it for the specific type, as in
/// `e as KeyboardEvent` (a static cast: `package:web` types are erased).
///
/// ```dart
/// scope.add(on(button, 'click', (_) => run()));
/// ```
Dispose on(EventTarget target, String type, void Function(Event event) handler, {bool capture = false}) {
  final listener = handler.toJS;
  target.addEventListener(type, listener, capture.toJS);
  var active = true;
  return () {
    if (!active) return;
    active = false;
    target.removeEventListener(type, listener, capture.toJS);
  };
}

/// Listens for [type] events on [root] and calls [handler] for those whose
/// target is inside a descendant of [root] matching [selector] (or [root]
/// itself, if it matches). [handler] receives that matching element.
///
/// One listener serves any number of children, including ones added later,
/// which suits re-rendered lists. Returns a [Dispose] that removes it.
///
/// ```dart
/// scope.add(delegate(list, 'click', '.row', (e, row) => select(row)));
/// ```
Dispose delegate(
  Element root,
  String type,
  String selector,
  void Function(Event event, Element match) handler, {
  bool capture = false,
}) => on(root, type, (event) {
  final match = _start(event.target)?.closest(selector);
  if (match != null && root.contains(match)) handler(event, match);
}, capture: capture);

/// The element an event target stands for: itself, or a text node's parent.
Element? _start(EventTarget? target) {
  if (target == null) return null;
  if (target.isA<Element>()) return target as Element;
  if (target.isA<Node>()) return (target as Node).parentElement;
  return null;
}
