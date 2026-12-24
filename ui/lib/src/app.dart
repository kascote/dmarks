import 'dart:async';

import 'package:domkit/domkit.dart';
import 'package:model/model.dart';
import 'package:observe/observe.dart';
import 'package:router/router.dart' as r;
import 'package:web/web.dart';

import '../state.dart';
import 'dialogs/editor.dart';
import 'dialogs/help.dart';
import 'dialogs/merge_dialog.dart';
import 'dialogs/prompt.dart';
import 'dialogs/retag_dialog.dart';
import 'keys.dart';
import 'views/bookmarklet_view.dart';
import 'views/list_view.dart';
import 'views/shell.dart';
import 'views/sidebar.dart';
import 'views/tags_view.dart';

/// Mounts the whole page on the elements of `index.html` and starts it on
/// the route in the page URL. The route and the URL stay in step via
/// [r.Router]: typing replaces the history entry, a change of view or tag
/// adds one, so Back works and every view can be bookmarked.
Dispose mountApp(AppState state, {r.Router<View>? router}) {
  final nav = router ?? r.Router<View>(viewRoutes);
  final scope = Disposer()
    ..add(nav.before(_canonicalize))
    ..add(nav.start());

  // Before anything binds to the route: syncing the URL starts from it.
  state.start(Route.fromLocation(nav.location.peek(), view: nav.match.peek()?.data));
  final search = $<HTMLInputElement>('#search');
  final bookmarks = $<HTMLElement>('#bookmarks');
  final tags = $<HTMLElement>('#tags');
  final bookmarklet = $<HTMLElement>('#bookmarklet');
  final prompt = Prompt(document.body!);
  final editor = Editor(document.body!, state);
  final help = KeyHelp(document.body!);
  final merge = MergeDialog(document.body!);
  final retag = RetagDialog(document.body!, state);

  scope
    ..add(prompt.dispose)
    ..add(editor.dispose)
    ..add(help.dispose)
    ..add(merge.dispose)
    ..add(retag.dispose)
    ..add(nav.bindLinks(document.body!))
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
    ..add(_syncFromRouter(nav, state))
    ..add(_syncToRouter(state, nav))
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

/// Redirects unknown paths and legacy `/?view=…` links to their canonical
/// path URL.
r.Guard _canonicalize(r.Navigation<View> nav) {
  final matched = nav.match;
  if (matched == null || (matched.data == View.all && nav.to.query('view') != null)) {
    return r.Redirect(Route.fromLocation(nav.to).toUrl());
  }
  return const r.Allow();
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

/// Updates [state] when the browser URL changes via Back/Forward or a
/// `[data-route]` link click.
Dispose _syncFromRouter(r.Router<View> router, AppState state) => effect(() {
  final loc = router.location.value;
  final matched = router.match.value;
  final next = Route.fromLocation(loc, view: matched?.data);
  if (next.toUrl() != state.route.peek().toUrl()) state.go(next);
});

/// Updates the browser URL and document title when [state]'s route changes.
Dispose _syncToRouter(AppState state, r.Router<View> router) {
  Route? last;
  return effect(() {
    final route = state.route.value;
    final previous = last ?? route;
    last = route;
    document.title = _title(route);
    final url = route.toUrl();
    if (url == router.location.peek().toUrl()) return;
    final replace = route.view == previous.view && route.sameTags(previous);
    router.navigate(url, replace: replace);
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
