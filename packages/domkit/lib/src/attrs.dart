import 'package:web/web.dart';

/// Adds [name] to [element]'s classes when [on] is true, removes it when
/// false. With [on] omitted, flips it. Returns whether the class is present.
bool toggleClass(Element element, String name, [bool? on]) =>
    on == null ? element.classList.toggle(name) : element.classList.toggle(name, on);

/// Sets attribute [name] to [value], or removes it when [value] is null.
void setAttr(Element element, String name, String? value) {
  if (value == null) {
    element.removeAttribute(name);
  } else {
    element.setAttribute(name, value);
  }
}

/// Sets or removes a boolean attribute such as `disabled` or `hidden`.
void setBoolAttr(Element element, String name, bool on) => element.toggleAttribute(name, on);

/// Sets the ARIA attribute `aria-[name]`.
///
/// A [bool] becomes `"true"`/`"false"` (as `aria-pressed`, `aria-selected`
/// and `aria-expanded` expect); `null` removes the attribute; anything else
/// is written with `toString()`.
///
/// ```dart
/// setAria(chip, 'pressed', true);   // aria-pressed="true"
/// ```
void setAria(Element element, String name, Object? value) => setAttr(element, 'aria-$name', value?.toString());

/// Moves focus to [element]. With [preventScroll], the page does not scroll
/// it into view.
void focus(HTMLElement element, {bool preventScroll = false}) =>
    element.focus(FocusOptions(preventScroll: preventScroll));

/// Elements that can take keyboard focus, by markup alone.
///
/// A selector cannot see CSS or ancestors, so it also matches elements that
/// are hidden, inside `inert` or a disabled `fieldset`; [focusFirst] skips
/// those.
const String focusableSelector =
    'a[href], area[href], button:not([disabled]), input:not([disabled]), '
    'select:not([disabled]), textarea:not([disabled]), summary, '
    '[tabindex]:not([tabindex="-1"]), [contenteditable=""], '
    '[contenteditable="true"], [contenteditable="plaintext-only"]';

/// Focuses the first focusable descendant of [within] that is rendered,
/// enabled (including through its `fieldset`) and not `inert`, and returns
/// it. Returns null (and leaves focus alone) when there is none.
HTMLElement? focusFirst(Element within) {
  final candidates = within.querySelectorAll(focusableSelector);
  for (var i = 0; i < candidates.length; i++) {
    final target = candidates.item(i)! as HTMLElement;
    if (_canFocus(target)) {
      focus(target);
      return target;
    }
  }
  return null;
}

bool _canFocus(HTMLElement e) =>
    !e.matches(':disabled') && e.closest('[inert]') == null && e.getClientRects().length > 0;
