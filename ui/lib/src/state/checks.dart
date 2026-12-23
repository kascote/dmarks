import 'package:model/model.dart';
import 'package:observe/observe.dart';

/// Which bookmarks are checked, to act on them at once: some of those
/// listed, or [every] bookmark the list's route matches, past the ones
/// listed too.
///
/// A range runs from the last bookmark checked or unchecked one by one to
/// another, as a shift-click does.
final class Checks {
  new(this._items, this._total);

  final ReadonlySignal<List<Bookmark>> _items;
  final ReadonlySignal<int> _total;

  /// The checked bookmarks among those listed; with [every], all of them.
  final ids = Signal<Set<BookmarkId>>(const {});

  /// Whether every bookmark the route matches is checked.
  final Signal<bool> every = Signal(false);

  /// How many are checked.
  late final ReadonlySignal<int> count = computed(() => every.value ? _total.value : ids.value.length);

  late final ReadonlySignal<bool> any = computed(() => count.value > 0);

  BookmarkId? _anchor;

  /// Checks [id] or unchecks it. Unchecking one of [every] leaves the
  /// others listed checked.
  void toggle(BookmarkId id) {
    final now = {...ids.peek()};
    if (!now.remove(id)) now.add(id);
    _anchor = id;
    batch(() {
      every.value = false;
      ids.value = now;
    });
  }

  /// Checks every bookmark listed from the last one toggled to [id].
  void extendTo(BookmarkId id) {
    final list = _items.peek();
    final to = list.indexWhere((b) => b.id == id);
    if (to < 0) return;
    final from = list.indexWhere((b) => b.id == _anchor);
    final start = from < 0 ? to : from;
    final (lo, hi) = start < to ? (start, to) : (to, start);
    ids.value = {...ids.peek(), for (final b in list.sublist(lo, hi + 1)) b.id};
    _anchor ??= id;
  }

  /// Checks every bookmark the route matches.
  void checkEvery() => batch(() {
    ids.value = {for (final b in _items.peek()) b.id};
    every.value = _total.peek() > 0;
  });

  void clear() {
    _anchor = null;
    batch(() {
      ids.value = const {};
      every.value = false;
    });
  }

  /// After the list loaded [items]: a load of the same route ([again])
  /// keeps the checks on the bookmarks still listed, any other clears them.
  void settle(List<Bookmark> items, {required bool again}) {
    if (!again) return clear();
    final listed = {for (final b in items) b.id};
    ids.value = every.peek() ? listed : ids.peek().intersection(listed);
    if (!listed.contains(_anchor)) _anchor = null;
  }

  /// The checked bookmarks among those listed, in their order.
  List<Bookmark> listed() {
    final on = ids.peek();
    return [
      for (final b in _items.peek())
        if (on.contains(b.id)) b,
    ];
  }
}
