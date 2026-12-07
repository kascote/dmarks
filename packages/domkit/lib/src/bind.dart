import 'package:observe/observe.dart';
import 'package:web/web.dart';

import 'build.dart';

/// Keeps [target]'s text content equal to [source]'s value, formatted with
/// [format] (default: `toString()`, with `null` as empty text).
///
/// Returns a [Dispose] that stops the binding.
Dispose bindText<T>(ReadonlySignal<T> source, Node target, [String Function(T value)? format]) => effect(() {
  final value = source.value;
  target.textContent = format != null ? format(value) : (value?.toString() ?? '');
});

/// Keeps class [name] on [target] while [source] is true.
///
/// Returns a [Dispose] that stops the binding (the class is left as is).
Dispose bindClass(ReadonlySignal<bool> source, Element target, String name) =>
    effect(() => target.classList.toggle(name, source.value));

/// Keeps attribute [name] of [target] equal to [source]'s value; a `null`
/// value removes the attribute.
///
/// Returns a [Dispose] that stops the binding (the attribute is left as is).
Dispose bindAttr(ReadonlySignal<String?> source, Element target, String name) => effect(() {
  final value = source.value;
  if (value == null) {
    target.removeAttribute(name);
  } else {
    target.setAttribute(name, value);
  }
});

/// Renders [source]'s items into [parent] with [build], and renders them all
/// again whenever [source] changes. No diffing: every change rebuilds every
/// child, which keeps it predictable for small lists.
///
/// [build] gets the current render's [Disposer]; anything it creates that
/// must be released (listeners, nested bindings) goes there, and is disposed
/// on the next render and when the binding stops. Signals read inside [build] are
/// not tracked; bind them through the item scope instead.
///
/// For clicks on rows, prefer one `delegate` on [parent] over a listener per
/// item.
///
/// Returns a [Dispose] that stops the binding and disposes the item scopes
/// (the rendered children stay).
///
/// Like every binding here: if the first render throws (in [build] or a
/// `format`), the binding is released and the error rethrown.
Dispose bindList<T>(ReadonlySignal<Iterable<T>> source, Element parent, Node Function(T item, Disposer scope) build) {
  final items = Disposer();
  final Dispose stop;
  try {
    stop = effect(() {
      final list = source.value;
      untracked(() {
        items.clear();
        replaceChildren(parent, [for (final item in list) build(item, items)]);
      });
    });
  } catch (_) {
    items.dispose(); // what a failed first render registered
    rethrow;
  }
  return () {
    stop();
    items.dispose();
  };
}
