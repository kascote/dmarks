import 'dart:async';

import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart';
import 'package:web/web.dart';

import 'dialogs/editor.dart';
import 'dialogs/help.dart';
import 'dialogs/merge_dialog.dart';
import 'dialogs/prompt.dart';
import 'dialogs/retag_dialog.dart';
import 'keys.dart';
import 'state/info.dart';
import 'state/route.dart';
import 'state/state.dart';
import 'views/bookmarklet_view.dart';
import 'views/list_view.dart';
import 'views/shell.dart';
import 'views/sidebar.dart';
import 'views/tags_view.dart';

/// Mounts the whole page on the elements of `index.html` and starts it on
/// the route in the page URL. The route and the URL stay in step: typing
/// replaces the history entry, a change of view or tag adds one, so Back
/// works and every view can be bookmarked.
Dispose mountApp(AppState state) {
  // Before anything binds to the route: syncing the URL starts from it.
  state.start(Route.parse(window.location.search));
  final search = $<HTMLInputElement>('#search');
  final bookmarks = $<HTMLElement>('#bookmarks');
  final tags = $<HTMLElement>('#tags');
  final bookmarklet = $<HTMLElement>('#bookmarklet');
  final prompt = Prompt(document.body!);
  final editor = Editor(document.body!, state);
  final help = KeyHelp(document.body!);
  final merge = MergeDialog(document.body!);
  final retag = RetagDialog(document.body!, state);

  final scope = Disposer()
    ..add(prompt.dispose)
    ..add(editor.dispose)
    ..add(help.dispose)
    ..add(merge.dispose)
    ..add(retag.dispose)
    ..add(mountStatus($<HTMLElement>('#status'), state.loadInfo))
    ..add(mountSidebar($<HTMLElement>('#side'), state))
    ..add(mountList(bookmarks, state, onEdit: editor.open, onRetag: () => unawaited(retag.open())))
    ..add(mountTags(tags, state, prompt, merge))
    ..add(mountBookmarklet(bookmarklet, window.location.origin))
    ..add(mountToast($<HTMLElement>('#toast'), state.notices))
    ..add(on($<HTMLElement>('#help'), 'click', (_) => help.open()))
    ..add(
      bindKeys(
        state,
        search: search,
        open: openBookmark,
        edit: editor.open,
        help: help.open,
        retag: () => unawaited(retag.open()),
      ),
    )
    ..add(effect(() => _showView(state.route.value.view, bookmarks: bookmarks, tags: tags, bookmarklet: bookmarklet)))
    ..add(effect(() => search.placeholder = _placeholder(state.route.value)))
    ..add(effect(() => _syncSearch(search, state.route.value.text)))
    ..add(_syncUrl(state))
    ..add(on(window, 'popstate', (_) => state.go(Route.parse(window.location.search))))
    ..add(state.dispose);
  return scope.dispose;
}

/// Shows the server's version in [target], loaded with [loadInfo]; while
/// loading it says so, and on failure it says the server is unreachable.
///
/// Returns a [Dispose] that stops updating [target].
Dispose mountStatus(HTMLElement target, Future<ServerInfo> Function() loadInfo) {
  final text = Signal('connecting…');
  final failed = Signal(false);
  final scope = Disposer()
    ..add(bindText(text, target))
    ..add(bindClass(failed, target, 'error'));
  unawaited(
    loadInfo().then(
      (info) => text.value = describeInfo(info),
      onError: (Object _) => batch(() {
        text.value = 'server unreachable';
        failed.value = true;
      }),
    ),
  );
  return scope.dispose;
}

void _showView(
  View view, {
  required HTMLElement bookmarks,
  required HTMLElement tags,
  required HTMLElement bookmarklet,
}) {
  setBoolAttr(bookmarks, 'hidden', !view.listsBookmarks);
  setBoolAttr(tags, 'hidden', view != View.tags);
  setBoolAttr(bookmarklet, 'hidden', view != View.bookmarklet);
}

String _placeholder(Route route) => switch (route) {
  Route(view: View.tags) => 'Filter tags',
  Route(view: View.bookmarklet) => 'Search bookmarks',
  Route(:final tags) when tags.isNotEmpty => 'Search in ${tags.join(' + ')}',
  _ => 'Search bookmarks',
};

/// Puts [text] in the search field when the route changes from elsewhere
/// (Back, Escape), without disturbing typing.
void _syncSearch(HTMLInputElement search, String text) {
  if (search.value != text) search.value = text;
}

Dispose _syncUrl(AppState state) {
  Route? last;
  return effect(() {
    final route = state.route.value;
    final previous = last ?? route;
    last = route;
    document.title = _title(route);
    final search = route.toSearch();
    if (search == window.location.search) return;
    final url = search.isEmpty ? window.location.pathname : search;
    if (route.view != previous.view || !route.sameTags(previous)) {
      window.history.pushState(null, '', url);
    } else {
      window.history.replaceState(null, '', url);
    }
  });
}

String _title(Route route) {
  final parts = [
    if (route.text.trim().isNotEmpty) route.text.trim(),
    if (route.tags.isNotEmpty) route.tags.join(' + '),
    if (route.view != View.all) route.view.label,
  ];
  return parts.isEmpty ? 'dmarks' : '${parts.join(' · ')} — dmarks';
}
