import 'package:web/web.dart';

/// Returns the first element matching [selectors] inside [within] (default:
/// the document).
///
/// Throws a [StateError] naming the selector when nothing matches, so a
/// missing element in the page fails loudly at startup instead of as a null
/// error later.
///
/// [T] is a static cast only: `package:web` types are erased at run time, so
/// a generic check that the element really is a [T] is not possible. Encode
/// the type in the selector (`'button#run'`) when it matters.
T $<T extends Element>(String selectors, {Element? within}) {
  final found = within == null ? document.querySelector(selectors) : within.querySelector(selectors);
  if (found == null) {
    final scope = within == null ? 'the document' : _describe(within);
    throw StateError('No element matches "$selectors" in $scope.');
  }
  return found as T;
}

/// Returns every element matching [selectors] inside [within] (default: the
/// document), in document order. Possibly empty.
///
/// [T] is a static cast only, as for [$].
List<T> $$<T extends Element>(String selectors, {Element? within}) {
  final list = within == null ? document.querySelectorAll(selectors) : within.querySelectorAll(selectors);
  return [for (var i = 0; i < list.length; i++) list.item(i)! as T];
}

/// Escapes [value] for a double-quoted CSS attribute selector such as
/// `[data-tag="${escapeAttr(name)}"]`.
String escapeAttr(String value) => value.replaceAll(r'\', r'\\').replaceAll('"', r'\"');

String _describe(Element e) {
  final id = e.id.isEmpty ? '' : '#${e.id}';
  return '<${e.localName}$id>';
}
