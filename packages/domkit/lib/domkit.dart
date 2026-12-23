/// A small DOM toolkit over `package:web`: typed queries, element builders,
/// disposable event listeners, class/attribute/ARIA/focus helpers, signal
/// bindings and a keyboard shortcut registry.
///
/// Every listener and binding returns a `Dispose` callback (from
/// `package:observe`) for a `Disposer` to own.
library;

export 'src/attrs.dart' show focus, focusFirst, focusableSelector, setAria, setAttr, setBoolAttr, toggleClass;
export 'src/bind.dart' show bindAttr, bindClass, bindList, bindText;
export 'src/build.dart' show el, replaceChildren, text;
export 'src/events.dart' show delegate, on;
export 'src/query.dart' show $, $$, escapeAttr;
export 'src/shortcuts.dart' show Shortcuts;
