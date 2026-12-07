import 'package:web/web.dart';

/// Creates an element.
///
/// - [classes] are added to `class`, [attrs] are set as attributes.
/// - [text] sets the text content; [children] are appended after it.
///
/// ```dart
/// final chip = el('button', classes: ['chip'], text: 'g',
///     attrs: {'aria-pressed': 'false'});
/// ```
///
/// [T] is a static cast only (see `$`); pick the type that matches [tag].
T el<T extends HTMLElement>(
  String tag, {
  String? id,
  Iterable<String> classes = const [],
  Map<String, String> attrs = const {},
  String? text,
  Iterable<Node> children = const [],
}) {
  final e = document.createElement(tag) as HTMLElement;
  if (id != null) e.id = id;
  // ignore: prefer_foreach (tear-offs of JS interop members are disallowed)
  for (final c in classes) {
    e.classList.add(c);
  }
  for (final MapEntry(:key, :value) in attrs.entries) {
    e.setAttribute(key, value);
  }
  if (text != null) e.textContent = text;
  // ignore: prefer_foreach (tear-offs of JS interop members are disallowed)
  for (final child in children) {
    e.appendChild(child);
  }
  return e as T;
}

/// Creates a text node.
Text text(String data) => document.createTextNode(data);

/// Replaces all children of [parent] with [children] in one DOM operation.
/// An empty [children] clears [parent].
void replaceChildren(Node parent, Iterable<Node> children) {
  final fragment = document.createDocumentFragment();
  // ignore: prefer_foreach (tear-offs of JS interop members are disallowed)
  for (final child in children) {
    fragment.appendChild(child);
  }
  // Node has no replaceChildren; Element, Document and fragments do.
  (parent as Element).replaceChildren(fragment);
}
