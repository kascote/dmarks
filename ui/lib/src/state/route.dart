import 'package:model/model.dart';
import 'package:router/matcher.dart' as r;

/// The page's views. Each but [tags] and [bookmarklet] is a list of
/// bookmarks ([listsBookmarks]); [path] is its URL path and [param] is its
/// short identifier (`data-view`, and legacy `?view=`).
enum View {
  all('', '/', 'All'),
  toRead('toread', '/toread', 'To read'),
  favorites('favorites', '/favorites', 'Favorites'),
  invalid('invalid', '/invalid', 'Invalid'),
  trash('trash', '/trash', 'Trash'),
  tags('tags', '/tags', 'Tags'),
  bookmarklet('bookmarklet', '/bookmarklet', 'Bookmarklet');

  new(this.param, this.path, this.label);

  final String param;
  final String path;
  final String label;

  bool get listsBookmarks => this != tags && this != bookmarklet;

  static View parse(String? param) => values.firstWhere((v) => v.param == (param ?? ''), orElse: () => all);

  /// How many bookmarks the view holds, per [stats]; `null` for a view
  /// that is not a list.
  int? count(Stats stats) => switch (this) {
    all => stats.active,
    toRead => stats.toRead,
    favorites => stats.favorites,
    invalid => stats.invalid,
    trash => stats.trash,
    tags || bookmarklet => null,
  };
}

/// Route definitions binding each [View]'s URL path to its [View].
final List<r.Route<View>> viewRoutes = List.unmodifiable([for (final v in View.values) r.Route<View>(v.path, v)]);

final _matcher = r.RouteMatcher<View>(viewRoutes);

/// What the page shows, all of it in its URL:
/// `/<view>?q=<search>&tag=<tag>&tag=<another>`. Default values are left out.
final class Route {
  const new({this.text = '', this.tags = const [], this.view = View.all});

  /// Reads a [r.RouteLocation] (with an optional pre-matched [view]).
  /// Unknown query parameters, empty tags, and repeated tags are dropped.
  /// Legacy `?view=` on `/` is still honoured for bookmarked URLs.
  factory fromLocation(r.RouteLocation location, {View? view}) {
    final matched = view ?? _matcher.matchLocation(location)?.data ?? View.all;
    final resolved = matched == View.all && location.query('view') != null
        ? View.parse(location.query('view'))
        : matched;
    final tags = {
      for (final t in location.queryAll['tag'] ?? const <String>[])
        if (t.trim().isNotEmpty) t.trim(),
    };
    return Route(text: location.query('q') ?? '', tags: tags.toList(), view: resolved);
  }

  /// Reads a page URL (`'/favorites?q=dart&tag=dev'`) or a query string
  /// (`'?q=dart&view=trash'`).
  factory parse(String url) {
    if (url.isEmpty) return const Route();
    final relative = url.startsWith('/') || url.startsWith('?') ? url : '?$url';
    return Route.fromLocation(r.RouteLocation.parse(relative));
  }

  /// The search box's text.
  final String text;

  /// The tags the list is narrowed to, in the order they were picked: a
  /// bookmark must have every one.
  final List<String> tags;
  final View view;

  /// Canonical relative URL: `/<view>?q=…&tag=…`, or `'/'` for the default
  /// route.
  String toUrl() => r.buildUrl(view.path, query: {if (text.isNotEmpty) 'q': text, if (tags.isNotEmpty) 'tag': tags});

  Route copyWith({String? text, List<String>? tags, View? view}) =>
      Route(text: text ?? this.text, tags: tags ?? this.tags, view: view ?? this.view);

  /// Whether [other] narrows to the same tags, in the same order.
  bool sameTags(Route other) => tags.length == other.tags.length && tags.indexed.every((e) => other.tags[e.$1] == e.$2);

  /// The bookmarks this route lists, one page of [limit] from [offset].
  BookmarkQuery query({int limit = BookmarkQuery.defaultLimit, int offset = 0}) => BookmarkQuery(
    text: text,
    tags: tags,
    tagMatch: tags.length > 1 ? TagMatch.all : TagMatch.any, // the same for one tag
    state: view == View.trash ? BookmarkState.deleted : BookmarkState.active,
    toRead: view == View.toRead ? true : null,
    favorite: view == View.favorites ? true : null,
    invalid: view == View.invalid ? true : null,
    sort: view == View.trash
        ? BookmarkSort.updated
        : text.trim().isEmpty
        ? BookmarkSort.created
        : BookmarkSort.relevance,
    limit: limit,
    offset: offset,
  );

  @override
  String toString() => 'Route(${toUrl()})';
}
