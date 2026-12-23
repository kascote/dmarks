import 'package:model/model.dart';

/// The page's views. Each but [tags] and [bookmarklet] is a list of
/// bookmarks ([listsBookmarks]); [param] is its name in the page URL
/// (`?view=`).
enum View {
  all('', 'All'),
  toRead('toread', 'To read'),
  favorites('favorites', 'Favorites'),
  invalid('invalid', 'Invalid'),
  trash('trash', 'Trash'),
  tags('tags', 'Tags'),
  bookmarklet('bookmarklet', 'Bookmarklet');

  new(this.param, this.label);

  final String param;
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

/// What the page shows, all of it in its URL:
/// `?q=<search>&tag=<tag>&tag=<another>&view=<view>`. Default values are
/// left out of the URL.
final class Route {
  const new({this.text = '', this.tags = const [], this.view = View.all});

  /// Reads a page URL's query string ([search], with or without the `?`).
  /// Unknown parameters and an unknown view are ignored, and so are empty
  /// and repeated tags.
  factory parse(String search) {
    final params = Uri(query: search.startsWith('?') ? search.substring(1) : search).queryParametersAll;
    final tags = {
      for (final t in params['tag'] ?? const <String>[])
        if (t.trim().isNotEmpty) t.trim(),
    };
    return Route(text: params['q']?.first ?? '', tags: tags.toList(), view: View.parse(params['view']?.first));
  }

  /// The search box's text.
  final String text;

  /// The tags the list is narrowed to, in the order they were picked: a
  /// bookmark must have every one.
  final List<String> tags;
  final View view;

  /// `?q=…&tag=…&view=…`, or an empty string for the default route.
  String toSearch() {
    final params = {
      if (text.isNotEmpty) 'q': text,
      if (tags.isNotEmpty) 'tag': tags,
      if (view != View.all) 'view': view.param,
    };
    return params.isEmpty ? '' : '?${Uri(queryParameters: params).query}';
  }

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
  String toString() => 'Route(${toSearch()})';
}
