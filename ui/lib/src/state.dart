import 'dart:async';

import 'package:model/model.dart';
import 'package:observe/observe.dart';

import 'api.dart';
import 'checks.dart';
import 'edit.dart';
import 'format.dart';
import 'route.dart';

/// A short message for the toast: what just happened, maybe with one
/// action such as Undo.
final class Notice {
  const new(this.text, {this.action, this.error = false});

  final String text;
  final ({String label, void Function() run})? action;
  final bool error;

  @override
  String toString() => 'Notice($text)';
}

/// Everything the page shows, as signals, and every change a person can
/// make. No DOM here: the views bind to these signals and call these
/// methods.
///
/// The list is one query to the server per [route], for its first
/// [pageSize] bookmarks: there is no paging, a search or a tag narrows it.
/// Typing waits for [debounce] of quiet, and a newer request cancels the
/// one in flight.
class AppState {
  new(
    this.api, {
    this.debounce = const Duration(milliseconds: 150),
    this.pageSize = BookmarkQuery.defaultLimit,
    this.noticeFor = const Duration(seconds: 6),
  });

  final Api api;
  final Duration debounce;
  final int pageSize;
  final Duration noticeFor;

  final Signal<Route> route = Signal(const Route());

  /// The first bookmarks of [route], and how many match in all.
  final items = Signal<List<Bookmark>>(const []);
  final Signal<int> total = Signal(0);
  final Signal<bool> loading = Signal(false);

  /// Why the list could not be loaded; `null` when it was.
  final loadError = Signal<String?>(null);

  /// Index into [items] of the keyboard selection; -1 for none.
  final Signal<int> selected = Signal(-1);

  final stats = Signal<Stats?>(null);

  /// Every tag with its count, for autocomplete and the tags view.
  final tags = Signal<List<Tag>>(const []);

  /// The tags on the bookmarks [route] matches (all of them, not only
  /// [items]), with how many of those have each, most first.
  final shownTags = Signal<List<Tag>>(const []);

  final notice = Signal<Notice?>(null);

  /// The bookmarks checked to act on at once.
  late final checks = Checks(items, total);

  /// Whether more bookmarks match than [items] holds.
  late final ReadonlySignal<bool> hasMore = computed(() => items.value.length < total.value);

  late final ReadonlySignal<Bookmark?> current = computed(() {
    final list = items.value;
    final i = selected.value;
    return i >= 0 && i < list.length ? list[i] : null;
  });

  Timer? _typing;
  Timer? _noticeTimer;
  Completer<void>? _cancel;
  int _generation = 0;

  /// The route [items] were loaded for, and as its URL query.
  Route _shownRoute = const Route();
  String? _shown;

  /// Shows [start] and loads the counts and the tags.
  void start(Route start) {
    go(start);
    refreshCounts();
  }

  /// Changes the search text; the list follows once typing pauses. On the
  /// bookmarklet page, which has nothing to search, it goes to All.
  void type(String text) {
    final r = route.peek();
    if (text == r.text) return;
    route.value = r.copyWith(text: text, view: r.view == View.bookmarklet ? View.all : null);
    _typing?.cancel();
    _typing = Timer(debounce, () => unawaited(_load()));
  }

  /// Shows [next] now.
  void go(Route next) {
    _typing?.cancel();
    route.value = next;
    unawaited(_load());
  }

  /// Narrows the list further, to bookmarks that also have [tag]. From a
  /// page that is not a list, it shows every bookmark with [tag].
  void pickTag(String tag) {
    final r = route.peek();
    if (!r.view.listsBookmarks) return go(Route(text: r.text, tags: [tag]));
    if (!r.tags.contains(tag)) go(r.copyWith(tags: [...r.tags, tag]));
  }

  /// Widens the list again: [tag] no longer narrows it.
  void dropTag(String tag) {
    final r = route.peek();
    if (r.tags.contains(tag)) go(r.copyWith(tags: [...r.tags]..remove(tag)));
  }

  /// Loads the list for the current route again. The selected bookmark
  /// stays selected.
  Future<void> reload() => _load();

  /// Moves the selection by [delta], staying within the list.
  void move(int delta) {
    final count = items.peek().length;
    if (count == 0) return;
    selected.value = (selected.peek() + delta).clamp(0, count - 1);
  }

  void select(BookmarkId id) {
    final i = items.peek().indexWhere((b) => b.id == id);
    if (i >= 0) selected.value = i;
  }

  Future<void> toggleFavorite(Bookmark b) =>
      _change(() => api.update(b.id, BookmarkPatch(favorite: !b.favorite)), _replace);

  Future<void> toggleToRead(Bookmark b) => _change(() => api.update(b.id, BookmarkPatch(toRead: !b.toRead)), _replace);

  /// Moves [b] to the trash, with an Undo that brings it back in place.
  Future<void> delete(Bookmark b) => _change(() => api.delete(b.id), (deleted) {
    final at = _remove(b.id);
    _notify(
      Notice(
        'Moved “${displayTitle(b)}” to the trash',
        action: (label: 'Undo', run: () => unawaited(_undoDelete(deleted, at))),
      ),
    );
  });

  /// Takes [b] out of the trash.
  Future<void> restore(Bookmark b) => _change(() => api.restore(b.id), (restored) {
    if (route.peek().view == View.trash) {
      _remove(b.id);
    } else {
      _replace(restored);
    }
    _notify(Notice('Restored “${displayTitle(b)}”'));
  });

  /// Saves [edit] to [b]. Throws an [ApiException] for the edit form to
  /// show (such as a URL another bookmark has); other failures too.
  Future<void> save(Bookmark b, Edit edit) async {
    final saved = await edit.save(api, b.id);
    if (saved == null) return;
    _replace(saved);
    refreshCounts();
  }

  /// Renames tag [from] to [to] (merging with [to] if it exists).
  Future<bool> renameTag(String from, String to) => _tagChange(() => api.renameTag(from, to), () {
    final name = normalizeTag(to);
    _retag({from}, name);
    _notify(Notice('Renamed “$from” to “$name”'));
  });

  /// Removes tag [name] from every bookmark.
  Future<bool> deleteTag(String name) => _tagChange(() => api.deleteTag(name), () {
    _retag({name}, null);
    _notify(Notice('Deleted tag “$name”'));
  });

  /// Merges every tag of [names] into [into]: one of them, or a new name.
  /// Completes with whether it worked; throws [InvalidTag] for a bad [into].
  Future<bool> mergeTags(List<String> names, String into) {
    final name = normalizeTag(into);
    return _tagChange(
      () async {
        for (final from in names) {
          if (from != name) await api.renameTag(from, name);
        }
      },
      () {
        _retag(names.toSet(), name);
        _notify(Notice('Merged ${names.length} tags into “$name”'));
      },
    );
  }

  /// Removes every tag of [names] from every bookmark. Completes with
  /// whether it worked.
  Future<bool> deleteTags(List<String> names) => _tagChange(
    () async {
      for (final name in names) {
        await api.deleteTag(name);
      }
    },
    () {
      _retag(names.toSet(), null);
      _notify(Notice(names.length == 1 ? 'Deleted tag “${names.single}”' : 'Deleted ${names.length} tags'));
    },
  );

  /// Favorites every checked bookmark, or, when every one listed already
  /// is, unfavorites them.
  Future<bool> favoriteChecked() {
    final on = !checks.listed().every((b) => b.favorite);
    return _bulk(BulkChange(favorite: on), (n) => on ? '${_marks(n)} in favorites' : '${_marks(n)} out of favorites');
  }

  /// Marks every checked bookmark to read, or, when every one listed
  /// already is, as read.
  Future<bool> toReadChecked() {
    final on = !checks.listed().every((b) => b.toRead);
    return _bulk(BulkChange(toRead: on), (n) => on ? '${_marks(n)} to read' : '${_marks(n)} marked as read');
  }

  /// Moves every checked bookmark to the trash, with an Undo.
  Future<bool> trashChecked() => _bulk(
    const BulkChange(trash: true),
    (n) => 'Moved ${_marks(n)} to the trash',
    undo: (ids) => _apply(BulkEdit.ids(ids, const BulkChange(trash: false)), (n) => 'Restored ${_marks(n)}'),
  );

  /// Takes every checked bookmark out of the trash.
  Future<bool> restoreChecked() => _bulk(const BulkChange(trash: false), (n) => 'Restored ${_marks(n)}');

  /// Puts tags [add] on every checked bookmark and takes [remove] off.
  Future<bool> retagChecked({List<String> add = const [], List<String> remove = const []}) =>
      _bulk(BulkChange(addTags: add, removeTags: remove), (n) => 'Changed the tags of ${_marks(n)}');

  static String _marks(int n) => n == 1 ? '1 bookmark' : '${formatCount(n)} bookmarks';

  /// Applies [change] to the checked bookmarks: every one the list's route
  /// matches, or those checked.
  Future<bool> _bulk(BulkChange change, String Function(int) done, {Future<bool> Function(List<BookmarkId>)? undo}) =>
      _apply(
        checks.every.peek()
            ? BulkEdit.query(_shownRoute.query(), change)
            : BulkEdit.ids(checks.ids.peek().toList(), change),
        done,
        undo: undo,
      );

  /// Applies [edit], then says so with [done] and loads the list again;
  /// the checks stay on the bookmarks still listed, but a move in or out
  /// of the trash clears them. With [undo] the notice offers it, on the
  /// same bookmarks.
  Future<bool> _apply(BulkEdit edit, String Function(int) done, {Future<bool> Function(List<BookmarkId>)? undo}) async {
    try {
      final ids = await api.bulk(edit);
      if (edit.change.trash != null) checks.clear();
      _notify(Notice(done(ids.length), action: undo == null ? null : (label: 'Undo', run: () => unawaited(undo(ids)))));
      await reload();
      return true;
    } on ApiException catch (e) {
      _notify(Notice(e.message, error: true));
      return false;
    } finally {
      refreshCounts();
    }
  }

  /// Loads [stats] and [tags] again; a failure leaves them as they were.
  void refreshCounts() {
    unawaited(_quietly(() async => stats.value = await api.stats()));
    unawaited(_quietly(() async => tags.value = await api.tags()));
  }

  void dismissNotice() {
    _noticeTimer?.cancel();
    notice.value = null;
  }

  void dispose() {
    _typing?.cancel();
    _noticeTimer?.cancel();
    _cancel?.complete();
  }

  Future<void> _load() async {
    _typing?.cancel();
    _cancel?.complete();
    final cancel = _cancel = Completer<void>();
    final generation = ++_generation;
    final r = route.peek();
    if (!r.view.listsBookmarks) return _settle(r, const Page([], 0), const []);

    loading.value = true;
    try {
      final query = r.query(limit: pageSize);
      // Both in flight at once; an error of the second waits for its turn.
      final tagsOf = api.tagsOf(query, cancel: cancel.future)..ignore();
      final page = await api.bookmarks(query, cancel: cancel.future);
      final shown = await tagsOf;
      if (generation == _generation) _settle(r, page, shown);
    } on Cancelled {
      return;
    } on ApiException catch (e) {
      if (generation == _generation) _fail(e.message);
    }
  }

  void _settle(Route r, Page<Bookmark> page, List<Tag> shown) {
    final items = page.items;
    final again = r.toSearch() == _shown;
    _shown = r.toSearch();
    _shownRoute = r;
    batch(() {
      checks.settle(items, again: again);
      selected.value = _selectionIn(items, again: again);
      this.items.value = items;
      total.value = page.total;
      shownTags.value = shown;
      loadError.value = null;
      loading.value = false;
      _cancel = null;
    });
  }

  /// Where the selection goes in freshly loaded [items]: a load of the route
  /// already on screen ([again]) keeps the selected bookmark, wherever it
  /// moved, or failing that the place; any other starts at the top.
  int _selectionIn(List<Bookmark> items, {required bool again}) {
    if (items.isEmpty) return -1;
    if (!again) return 0;
    final id = current.peek()?.id;
    final at = id == null ? -1 : items.indexWhere((b) => b.id == id);
    return at >= 0 ? at : selected.peek().clamp(0, items.length - 1);
  }

  void _fail(String message) => batch(() {
    loadError.value = message;
    loading.value = false;
    _cancel = null;
  });

  Future<void> _undoDelete(Bookmark b, int at) => _change(() => api.restore(b.id), (restored) {
    dismissNotice();
    if (route.peek().view == View.trash) return;
    final list = [...items.peek()]..insert(at.clamp(0, items.peek().length), restored);
    batch(() {
      items.value = list;
      total.value = total.peek() + 1;
      selected.value = at.clamp(0, list.length - 1);
    });
  });

  /// Runs [call]; on success hands its bookmark to [then] and refreshes the
  /// counts, on failure says why.
  Future<void> _change(Future<Bookmark> Function() call, void Function(Bookmark) then) async {
    try {
      then(await call());
      refreshCounts();
    } on ApiException catch (e) {
      _notify(Notice(e.message, error: true));
    }
  }

  /// Runs [call], a change to tags, then [then]; on failure says why. Either
  /// way the counts and tags are loaded again, as a change of several tags
  /// may have half happened.
  Future<bool> _tagChange(Future<void> Function() call, void Function() then) async {
    try {
      await call();
      then();
      if (route.peek().view != View.tags) await reload();
      return true;
    } on ApiException catch (e) {
      _notify(Notice(e.message, error: true));
    } on InvalidTag catch (e) {
      _notify(Notice(e.message, error: true));
    } finally {
      refreshCounts();
    }
    return false;
  }

  /// After tags [gone] were renamed to [to] (or deleted, with `null`), the
  /// route narrows by the new name instead (or no longer by them).
  void _retag(Set<String> gone, String? to) {
    final r = route.peek();
    if (!r.tags.any(gone.contains)) return;
    final tags = {
      for (final t in r.tags)
        if (!gone.contains(t)) t else ?to,
    }.toList();
    route.value = r.copyWith(tags: tags);
  }

  void _replace(Bookmark b) {
    items.value = [
      for (final old in items.peek())
        if (old.id == b.id) b else old,
    ];
  }

  /// Drops bookmark [id] from the list; returns where it was.
  int _remove(BookmarkId id) {
    final list = items.peek();
    final at = list.indexWhere((b) => b.id == id);
    if (at < 0) return 0;
    final rest = [...list]..removeAt(at);
    batch(() {
      items.value = rest;
      total.value = total.peek() - 1;
      selected.value = rest.isEmpty ? -1 : selected.peek().clamp(0, rest.length - 1);
    });
    return at;
  }

  void _notify(Notice next) {
    _noticeTimer?.cancel();
    notice.value = next;
    _noticeTimer = Timer(noticeFor, () => notice.value = null);
  }

  static Future<void> _quietly(Future<void> Function() call) async {
    try {
      await call();
    } on ApiException {
      return;
    }
  }
}
